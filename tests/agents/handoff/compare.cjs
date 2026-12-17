const assert = require('node:assert/strict')
const {read, hash, questions, models} = require('./client.cjs')
const {engines, notes, targets, render, budget} = require('./ranking.cjs')
const {reviewedTrials} = require('./results.cjs')

function evidence(key, ids) {
  const context = render(ids)
  const target = targets.get(key)
  const full = context.includes(notes.find(n => n.id === target).body)
  return {context, rank: ids.indexOf(target) + 1, full: full ? 'yes' : 'no', bytes: Buffer.byteLength(context)}
}

function exportRows(dir, grades) {
  console.log('run,task,access,model,engine,grade,unsupported,seconds,calls,input,cached,output,total,ids,rank,full,bytes,prompt_sha256,artifact_sha256')
  for (const t of reviewedTrials(dir, grades)) {
    const {ids} = t.lookups[0]
    const {context, rank, full, bytes} = evidence(t.key, ids)
    assert(t.prompt.endsWith('Initial results for your request\n' + context))
    const {usage} = t
    const total = usage ? usage.input_tokens + usage.output_tokens : ''
    console.log([t.id, t.key, t.access, t.model, t.mode, t.grade, t.unsupported, t.seconds, t.calls, usage?.input_tokens,
      usage?.cached_input_tokens, usage?.output_tokens, total, ids.join(' '), rank, full, bytes, hash(t.prompt), t.digest].join(','))
  }
}

function csv(filename) {
  const [header, ...lines] = read(filename).trimEnd().split(/\r?\n/)
  const names = header.split(',')
  return lines.map(line => {
    const fields = line.split(',')
    assert.equal(fields.length, names.length)
    return Object.fromEntries(names.map((name, i) => [name, fields[i]]))
  })
}

function pairs(filename) {
  const rows = csv(filename)
  assert.equal(rows.length, 32)
  assert.equal(new Set(rows.map(r => r.run)).size, rows.length)
  for (const row of rows) {
    assert(questions.has(row.task) && models.includes(row.model) && ['replay', 'expired'].includes(row.access))
    assert(['complete', 'incorrect', 'unresolved', 'timeout'].includes(row.grade))
    assert(['yes', 'no', 'unknown'].includes(row.unsupported))
    for (const key of ['prompt_sha256', 'artifact_sha256']) assert.match(row[key], /^[0-9a-f]{64}$/)
    for (const key of ['calls', 'input', 'cached', 'output', 'total']) assert.match(row[key], /^\d+$/)
    assert(row.seconds && Number.isFinite(+row.seconds) && +row.seconds >= 0)
    assert(+row.cached <= +row.input && +row.input + +row.output === +row.total)
    const ids = row.ids ? row.ids.split(' ') : []
    const {context, rank, full, bytes} = evidence(row.task, ids)
    assert.equal(+row.rank, rank)
    assert.equal(row.full, full)
    assert.equal(+row.bytes, bytes)
    assert(bytes <= budget)
    row.context = context
    row.uncached = +row.input - +row.cached
  }
  const groups = Map.groupBy(rows, r => [r.task, r.model, r.access].join('/'))
  assert.equal(groups.size, 16)
  return [...groups.values()].map(group => {
    assert.deepEqual(group.map(r => r.engine).sort(), [...engines].sort())
    const [md, lb] = engines.map(e => group.find(row => row.engine === e))
    const same = md.prompt_sha256 === lb.prompt_sha256
    assert.equal(same, md.context === lb.context)
    return {md, lb, same}
  })
}

function summary(filename) {
  const all = pairs(filename)
  for (const subset of ['all', 'identical', 'different', ...models, 'replay', 'expired']) {
    const selected = all.filter(({md, same}) => ['all', same ? 'identical' : 'different', md.model, md.access].includes(subset))
    if (selected.length === 0) continue
    const result = {subset, pairs: selected.length}
    for (const key of ['md', 'lb']) {
      const data = selected.map(pair => pair[key])
      result[key] = {complete: data.filter(r => r.grade === 'complete').length,
        unsupported: data.filter(r => r.unsupported === 'yes').length}
    }
    const lower = {}
    for (const field of ['seconds', 'calls', 'total', 'cached', 'uncached', 'output']) {
      for (const key of ['md', 'lb']) {
        result[key][field] = +selected.reduce((sum, pair) => sum + Number(pair[key][field]), 0).toFixed(3)
      }
      const deltas = selected.map(p => +p.lb[field] - +p.md[field])
      lower[field] = {markdown: deltas.filter(d => d > 0).length, lorebin: deltas.filter(d => d < 0).length,
        meanAbsoluteGap: +(deltas.reduce((sum, d) => sum + Math.abs(d), 0) / selected.length).toFixed(3)}
    }
    console.log(JSON.stringify({...result, lower}))
  }
}

function fixed(filename) {
  const rows = csv(filename)
  const positives = rows.filter(r => r.target !== '-')
  const negatives = rows.filter(r => r.target === '-')
  assert.equal(positives.length, 18)
  assert.equal(negatives.length, 1)
  for (const engine of engines) {
    const ranks = positives.map(row => row[engine].split(' ').indexOf(row.target) + 1)
    console.log(JSON.stringify({engine, first: ranks.filter(r => r === 1).length,
      topThree: ranks.filter(r => r > 0 && r <= 3).length, empty: negatives.filter(r => !r[engine]).length}))
  }
}

const [, , action, source, grades] = process.argv
if (action === 'export') exportRows(source, grades)
else if (action === 'summary') summary(source)
else if (action === 'fixed') fixed(source)
else throw new Error('Use export READERS GRADES, summary CSV or fixed CSV')
