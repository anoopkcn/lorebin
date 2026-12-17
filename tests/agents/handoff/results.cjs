const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {randomBytes} = require('node:crypto')
const {read, write, file, hash, questions, models} = require('./client.cjs')

const [, , action, source, target] = process.argv
const findings = JSON.parse(read(file('findings.json')))
const setups = ['git', 'markdown', 'lorebin', 'auto']
const grades = ['complete', 'unresolved', 'incorrect', 'timeout']
const flags = ['yes', 'no', 'unknown']

function trials(dir) {
  const {schedule, manifest} = JSON.parse(read(path.join(dir, 'manifest.json')))
  assert.equal(schedule.length, 32)
  return schedule.map(row => {
    const load = name => read(path.join(dir, row.id, name))
    const {row: actual, result, storeMs, lookups} = JSON.parse(load('trial.json'))
    assert.deepEqual(actual, row)
    assert.deepEqual(JSON.parse(load('inputs.json')), manifest[row.id])
    assert.equal(result.git, manifest[row.id].head)
    assert.equal(result.changes, '')
    assert(['ok', 'timeout'].includes(result.status))
    const answer = result.status === 'ok' ? load('answer') : 'Timeout'
    const commands = JSON.parse(load('commands.json'))
    assert.equal(result.calls, commands.length)
    const prompt = load('prompt')
    if (manifest[row.id].prompt) {
      assert.equal(hash(prompt), manifest[row.id].prompt)
      assert.deepEqual(lookups, [{source: 'supplied', ids: manifest[row.id].ids}])
    }
    const digest = hash(JSON.stringify([row, result, lookups, prompt, commands, answer]))
    return {...row, ...result, answer, lookups, prompt, digest, storeMs}
  })
}

function blind(dir, out) {
  fs.mkdirSync(out)
  const mapping = {}
  for (const trial of trials(dir)) {
    const label = randomBytes(5).toString('hex')
    const response = trial.answer.replaceAll(path.resolve(dir, trial.id), '[session]').replace(/\b[a-f0-9]{12}\b/g, '[note]')
    write(path.join(out, label), questions.get(trial.key) + '\n\n' + response)
    mapping[label] = {id: trial.id, digest: trial.digest}
  }
  write(path.join(dir, 'labels.json'), JSON.stringify(mapping))
  write(path.join(out, 'grades.tsv'), Object.keys(mapping).sort().map(key => key + '\t\t').join('\n') + '\n')
}

function reviewedTrials(dir, gradeFile) {
  const mapping = JSON.parse(read(path.join(dir, 'labels.json')))
  const reviewed = new Map()
  for (const line of read(gradeFile).trimEnd().split(/\r?\n/)) {
    const [label, grade, unsupported] = line.split('\t')
    assert(grades.includes(grade))
    assert(flags.includes(unsupported))
    const {id, digest} = mapping[label]
    assert(!reviewed.has(id))
    reviewed.set(id, {grade, unsupported, digest})
  }
  return trials(dir).map(t => {
    const review = reviewed.get(t.id)
    assert(review, 'Missing grade for run ' + t.id)
    assert.equal(review.digest, t.digest)
    assert.equal(t.status === 'timeout', review.grade === 'timeout')
    return {...t, grade: review.grade, unsupported: review.unsupported}
  })
}

function exportScores(dir, gradeFile) {
  console.log('run,task,access,model,setup,grade,unsupported,seconds,calls,input,cached,output,total,lookup_calls,supplied_rank,supplied_body,opened_target,setup_ms,artifact_sha256')
  for (const t of reviewedTrials(dir, gradeFile)) {
    const {usage} = t
    const total = usage ? usage.input_tokens + usage.output_tokens : ''
    const supplied = t.lookups.filter(l => l.source === 'supplied')
    assert.equal(supplied.length, Number(t.mode === 'auto'))
    const note = findings[[...questions.keys()].indexOf(t.key)]
    const id = hash(note.title).slice(0, 12)
    const rank = supplied.length ? supplied[0].ids.indexOf(id) + 1 : ''
    const opened = t.lookups.some(l => l.opened.includes(id))
    const full = supplied.length ? (t.prompt.includes(note.body) ? 'yes' : 'no') : ''
    console.log([t.id, t.key, t.access, t.model, t.mode, t.grade, t.unsupported, t.seconds, t.calls,
      usage?.input_tokens, usage?.cached_input_tokens, usage?.output_tokens, total, t.lookups.length - supplied.length,
      rank, full, ['lorebin', 'auto'].includes(t.mode) ? Number(opened) : '', t.storeMs.toFixed(2), t.digest].join(','))
  }
}

function producer(dir) {
  console.log('step,model,seconds,calls,input,cached,output,total')
  for (const step of ['investigate', 'record']) {
    const {status, model, seconds, calls, usage} = JSON.parse(read(path.join(dir, step, 'result.json')))
    assert.equal(status, 'ok')
    console.log([step, model, seconds, calls, usage.input_tokens, usage.cached_input_tokens, usage.output_tokens,
      usage.input_tokens + usage.output_tokens].join(','))
  }
}

function summary(filename) {
  const [header, ...lines] = read(filename).trimEnd().split(/\r?\n/)
  const names = header.split(',')
  const rows = lines.map(line => {
    const fields = line.split(',')
    assert.equal(fields.length, names.length)
    const r = Object.fromEntries(names.map((name, i) => [name, fields[i]]))
    assert.match(r.artifact_sha256, /^[0-9a-f]{64}$/)
    assert(questions.has(r.task) && models.includes(r.model) && ['replay', 'expired'].includes(r.access))
    assert(grades.includes(r.grade) && flags.includes(r.unsupported))
    for (const key of ['input', 'cached', 'output', 'total', 'calls', 'lookup_calls']) assert.match(r[key], /^\d+$/)
    assert(r.seconds && Number.isFinite(+r.seconds) && +r.seconds >= 0)
    assert(+r.input + +r.output === +r.total && +r.input >= +r.cached)
    return r
  })
  assert.equal(rows.length, 32)
  assert.equal(new Set(rows.map(r => r.run)).size, rows.length)
  const groups = Map.groupBy(rows, r => [r.task, r.model].join('/'))
  assert.equal(groups.size, 8)
  for (const group of groups.values()) {
    assert(group.every(r => r.access === group[0].access))
    assert.deepEqual(group.map(r => r.setup).sort(), [...setups].sort())
  }
  for (const subset of ['replay', 'expired', 'combined', ...models]) {
    const subsetRows = rows.filter(r => subset === 'combined' || r.access === subset || r.model === subset)
    for (const setup of setups) {
      const data = subsetRows.filter(r => r.setup === setup)
      assert.equal(data.length, subset === 'combined' ? 8 : 4)
      const sum = key => data.reduce((s, row) => s + Number(row[key]), 0)
      console.log(JSON.stringify({subset, setup, complete: data.filter(r => r.grade === 'complete').length,
        unresolved: data.filter(r => r.grade === 'unresolved').length, unsupported: data.filter(r => r.unsupported === 'yes').length,
        seconds: +sum('seconds').toFixed(3), calls: sum('calls'), tokens: sum('total'),
        cachedInput: sum('cached'), uncachedInput: sum('input') - sum('cached'), output: sum('output'), lookups: sum('lookup_calls')}))
    }
  }
}

if (require.main === module) {
  if (action === 'blind') blind(source, target)
  else if (action === 'producer') producer(source)
  else if (action === 'export') exportScores(source, target)
  else if (action === 'summary') summary(source)
  else throw new Error('Use producer DIR, blind READERS OUT, export READERS GRADES or summary CSV')
}

module.exports = {reviewedTrials}
