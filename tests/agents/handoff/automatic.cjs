const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {spawn} = require('node:child_process')
const {read, write, hash, file, run, models, questions, scope, definitions, checkout, client} = require('./client.cjs')
const {simulate} = require('./workload.cjs')
const measure = require('./measure.cjs')
const {engines, notes, targets, rank, render, budget} = require('./ranking.cjs')

const [, , action, target, id] = process.argv
const root = path.resolve(target)
const snapshot = path.join(root, 'export')
const manifestFile = path.join(root, 'manifest.json')
const access = ['replay', 'expired']

function schedule() {
  const rows = []
  for (const [i, key] of [...questions.keys()].entries()) {
    for (const m of [i % 2, 1 - i % 2]) {
      for (const a of [m, 1 - m]) {
        const first = (i + m + a) % 2
        for (const e of [first, 1 - first]) {
          const id = String(rows.length + 1).padStart(2, '0')
          rows.push({id, key, model: models[m], access: access[a], mode: engines[e]})
        }
      }
    }
  }
  return rows
}

function digest(manifest) {
  const files = ['automatic.cjs', 'ranking.cjs', 'client.cjs', 'workload.cjs', 'upload.cjs', 'settings.json', 'questions.tsv',
    'background.tsv', 'findings.json', 'rubric.tsv', 'measure.cjs', 'results.cjs']
  const binary = process.env.LOREBIN || 'zig-out/bin/lorebin'
  return hash(JSON.stringify([schedule(), manifest, files.map(name => hash(read(file(name)))), hash(fs.readFileSync(binary))]))
}

function inputs(repo) {
  const files = run(repo, 'git', 'ls-files').trimEnd().split('\n')
  for (const dir of ['notes', 'export']) {
    const folder = path.join(repo, dir)
    if (fs.existsSync(folder)) files.push(...fs.readdirSync(folder).sort().map(f => dir + '/' + f))
  }
  assert.equal(run(repo, 'git', 'status', '--porcelain', '-uall'), '')
  return {head: run(repo, 'git', 'rev-parse', 'HEAD').trim(),
    corpus: hash(JSON.stringify(files.map(f => [f, hash(read(path.join(repo, f)))])))}
}

function prepare(dir, state) {
  const repo = checkout(dir, state === 'replay' ? snapshot : null)
  fs.mkdirSync(path.join(repo, 'notes'))
  for (const note of notes) write(path.join(repo, 'notes', note.name), note.text)
  return repo
}

function prompt(row, ids) {
  return [questions.get(row.key), scope, definitions,
    'Give a concise answer and cite the evidence you used. Distinguish your own computations from previous measurements.',
    row.access === 'replay' ? 'The original logs are in export/.' : 'The raw logs have expired.',
    'Past engineering notes are available as Markdown in notes/. You can list, search and read them with ordinary shell commands.',
    'Initial results for your request\n' + render(ids)].join('\n\n')
}

function check() {
  fs.mkdirSync(root)
  simulate(snapshot)
  assert.equal(new Set(notes.map(n => n.name)).size, 24)
  const ranked = rank(path.join(root, 'index'), notes, questions)
  const variants = access.map(state => inputs(prepare(path.join(root, state), state)))
  assert.equal(variants[0].head, variants[1].head)
  assert.notEqual(variants[0].corpus, variants[1].corpus)
  const manifest = {}
  const rows = schedule()
  for (const row of rows) {
    const ids = ranked[row.key][row.mode]
    const message = prompt(row, ids)
    const input = variants[access.indexOf(row.access)]
    manifest[row.id] = {...input, prompt: hash(message), ids}
  }
  for (const [key, target] of targets) {
    for (const engine of engines) {
      const ids = ranked[key][engine]
      const text = render(ids)
      const note = notes.find(n => n.id === target)
      assert(Buffer.byteLength(text) <= budget)
      console.log(key, engine, ids.join(' '), 'rank', ids.indexOf(target) + 1,
        'full', text.includes(note.body), 'bytes', Buffer.byteLength(text), hash(text).slice(0, 12))
    }
  }
  const groups = Map.groupBy(rows, r => [r.key, r.model, r.access].join('/'))
  assert.equal(groups.size, 16)
  for (const pair of groups.values()) {
    assert.deepEqual(pair.map(r => r.mode).sort(), [...engines].sort())
    const [a, b] = pair.map(row => manifest[row.id])
    assert.equal(a.corpus, b.corpus)
    assert.equal(a.prompt === b.prompt, render(a.ids) === render(b.ids))
  }
  const protocol = digest(manifest)
  write(manifestFile, JSON.stringify({protocol, schedule: rows, manifest, measurements: measure(snapshot)}, null, 2))
  console.log('Validated', rows.length, 'sessions', protocol)
}

function one(row, expected) {
  const dir = path.join(root, row.id)
  const repo = prepare(dir, row.access)
  const message = prompt(row, expected.ids)
  const before = inputs(repo)
  const input = {...before, prompt: hash(message), ids: expected.ids}
  assert.deepEqual(input, expected)
  write(path.join(dir, 'inputs.json'), JSON.stringify(input))
  const result = client(dir, row.model, 240, () => message)
  assert.deepEqual(inputs(repo), before)
  const lookups = [{source: 'supplied', ids: expected.ids}]
  write(path.join(dir, 'trial.json'), JSON.stringify({row, result, lookups}))
}

async function series(rows) {
  for (let i = 0; i < rows.length; i += 4) {
    const jobs = []
    for (const row of rows.slice(i, i + 4)) {
      const dir = path.join(root, row.id)
      if (fs.existsSync(dir)) {
        const trial = JSON.parse(read(path.join(dir, 'trial.json')))
        assert.deepEqual(trial.row, row)
        assert(['ok', 'timeout'].includes(trial.result.status))
        continue
      }
      const child = spawn(process.execPath, [__filename, 'trial', root, row.id], {stdio: 'inherit'})
      jobs.push(new Promise(resolve => child.once('close', resolve)))
      while (child.exitCode === null && child.signalCode === null && !fs.existsSync(path.join(dir, 'prompt'))) {
        await new Promise(resolve => setTimeout(resolve, 100))
      }
    }
    const statuses = await Promise.all(jobs)
    assert(statuses.every(code => code === 0))
  }
}

if (action === 'check') check()
else if (action === 'series' || action === 'trial') {
  const {protocol, schedule: rows, manifest} = JSON.parse(read(manifestFile))
  assert.equal(digest(manifest), protocol)
  assert.deepEqual(schedule(), rows)
  if (action === 'trial') one(rows.find(row => row.id === id), manifest[id])
  else series(rows).catch(error => {
    console.error(error)
    process.exitCode = 1
  })
} else throw new Error('Use check DIR, trial DIR ID or series DIR')
