const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {spawn} = require('node:child_process')
const {read, write, hash, file, run, table, models, questions, scope, definitions, checkout, client} = require('./client.cjs')
const {simulate} = require('./workload.cjs')
const measure = require('./measure.cjs')
const {lookup} = require('../discovery/lookup.cjs')

const [, , action, target, trial] = process.argv
const root = path.resolve(target)
const binary = fs.realpathSync(process.env.LOREBIN || 'zig-out/bin/lorebin')
const modes = ['git', 'markdown', 'lorebin', 'auto']
const logFile = dir => path.join(dir, 'tmp/service/.lorebin/lookups.jsonl')
const logs = dir => fs.existsSync(logFile(dir)) ? read(logFile(dir)).trimEnd().split('\n').map(JSON.parse) : []
const snapshot = path.join(root, 'export')
const findings = JSON.parse(read(file('findings.json')))
const notes = [...findings, ...table('background').map(([title, body]) => ({title, body}))]
  .sort((a, b) => a.title < b.title ? -1 : 1)
  .map(({title, body}, i) => {
    const id = hash(title).slice(0, 12)
    const name = title.toLowerCase().replace(/[^a-z0-9]+/g, '-') + '.md'
    const created = '2026-03-03T10:00:' + String(i).padStart(2, '0') + '.000Z'
    const text = ['# ' + title, '', '- TYPE: finding', '- CREATED: ' + created, '', '## Findings', '', body, ''].join('\n')
    return {id, name, text}
  })

function schedule() {
  const rows = []
  const order = [0, 1, 3, 2]
  for (const [i, key] of [...questions.keys()].entries()) {
    for (const model of [i % 2, 1 - i % 2]) {
      const access = (i + model) % 2 === 0 ? 'replay' : 'expired'
      const first = i ^ (model * 2)
      for (const step of order) {
        const id = String(rows.length + 1).padStart(2, '0')
        rows.push({id, key, model: models[model], access, mode: modes[(first + step) % 4]})
      }
    }
  }
  return rows
}

function digest() {
  const files = ['run.cjs', 'client.cjs', 'workload.cjs', 'upload.cjs', 'settings.json', 'questions.tsv', 'background.tsv',
    'findings.json', 'measure.cjs', 'rubric.tsv', 'lookup.sh', '../discovery/lookup.cjs']
  return hash(JSON.stringify([schedule(), files.map(name => hash(read(file(name)))), hash(fs.readFileSync(binary))]))
}

function inputs(dir, row) {
  const repo = path.join(dir, 'repo')
  const store = path.join(dir, 'tmp/service/.lorebin')
  const result = {
    head: run(repo, 'git', 'rev-parse', 'HEAD').trim(),
    question: hash(questions.get(row.key)),
    logs: fs.existsSync(path.join(repo, 'export')) ? ['sender', 'sink'].map(n => hash(read(path.join(repo, 'export', n + '.jsonl')))) : [],
    notes: []
  }
  if (row.mode !== 'git') {
    for (const note of notes) {
      const name = row.mode === 'markdown' ? path.join(repo, 'notes', note.name) : path.join(store, 'records', note.id, 'RECORD.md')
      assert.equal(read(name), note.text)
      result.notes.push(hash(note.text))
    }
  }
  assert.equal(fs.existsSync(path.join(repo, 'notes')), row.mode === 'markdown')
  assert.equal(fs.existsSync(path.join(repo, 'lorebin')), ['auto', 'lorebin'].includes(row.mode))
  assert.equal(result.logs.length, row.access === 'replay' ? 2 : 0)
  return result
}

function prepare(dir, row) {
  const repo = checkout(dir, row.access === 'replay' ? snapshot : null)
  const service = path.join(dir, 'tmp/service')
  const store = path.join(service, '.lorebin')
  const start = performance.now()
  if (row.mode === 'markdown') {
    fs.mkdirSync(path.join(repo, 'notes'))
    for (const note of notes) write(path.join(repo, 'notes', note.name), note.text)
  } else if (row.mode !== 'git') {
    for (const note of notes) {
      const folder = path.join(store, 'records', note.id)
      fs.mkdirSync(folder, {recursive: true})
      write(path.join(folder, 'RECORD.md'), note.text)
    }
    fs.copyFileSync(binary, path.join(store, 'bin'))
    fs.copyFileSync(file('../discovery/lookup.cjs'), path.join(service, 'lookup'))
    fs.chmodSync(path.join(service, 'lookup'), 0o700)
    const wrapper = path.join(repo, 'lorebin')
    fs.copyFileSync(file('lookup.sh'), wrapper)
    fs.chmodSync(wrapper, 0o700)
    const opts = {cwd: service, env: {...process.env, HOME: path.join(dir, 'home'), XDG_DATA_HOME: path.join(store, 'data')}}
    require('node:child_process').execFileSync(binary, ['sync'], opts)
  }
  const storeMs = performance.now() - start
  assert.equal(run(repo, 'git', 'status', '--porcelain'), '')
  const input = inputs(dir, row)
  write(path.join(dir, 'inputs.json'), JSON.stringify(input))
  return {input, storeMs}
}

function prompt(dir, row) {
  const question = questions.get(row.key)
  const parts = [question, scope, definitions,
    'Give a concise answer and cite the evidence you used. Distinguish your own computations from previous measurements.',
    row.access === 'replay' ? 'The original logs are in export/.' : 'The raw logs have expired.']
  if (row.mode === 'markdown') parts.push('Past engineering notes are available as Markdown in notes/. You can list, search and read them with ordinary shell commands.')
  if (row.mode === 'lorebin' || row.mode === 'auto') {
    parts.push('Past engineering notes are available via ./lorebin. Use ./lorebin search QUERY, ./lorebin list --all or ./lorebin show ID --full. Do not inspect the wrapper or its storage.')
  }
  if (row.mode === 'auto') {
    const result = lookup(path.join(dir, 'tmp/service'), 'supplied', ['search', '--local', '--limit', '3', '--max-bytes', '2400', question])
    assert.equal(result.status, 0)
    parts.push('Initial results for your request\n' + result.stdout)
  }
  return parts.join('\n\n')
}

function check() {
  fs.mkdirSync(root)
  simulate(snapshot)
  assert.equal(new Set(notes.map(n => n.id)).size, 24)
  const protocol = digest()
  const manifest = {}
  for (const row of schedule()) {
    const dir = path.join(root, 'check-' + row.id)
    const {input} = prepare(dir, row)
    manifest[row.id] = input
    const message = prompt(dir, row)
    const repo = path.join(dir, 'repo')
    if (row.mode === 'auto') {
      const [first] = logs(dir)
      assert.equal(first.args.at(-1), questions.get(row.key))
      assert(first.ids.length <= 3)
      console.log(row.key, row.access, 'supplied', first.ids)
    } else assert(!findings.some(n => message.includes(n.body)))
    if (row.mode === 'lorebin' || row.mode === 'auto') {
      assert.equal(JSON.parse(run(repo, './lorebin', 'list', '--all', '--json')).result.length, 24)
      run(repo, './lorebin', 'show', notes[0].id, '--full')
      assert.deepEqual(logs(dir).at(-1).opened, [notes[0].id])
    }
    const baseline = manifest[String(Math.floor((Number(row.id) - 1) / 4) * 4 + 1).padStart(2, '0')]
    assert.deepEqual({...input, notes: []}, {...baseline, notes: []})
  }
  assert.equal(new Set(Object.values(manifest).map(i => i.head)).size, 1)
  assert.equal(digest(), protocol)
  write(path.join(root, 'manifest.json'), JSON.stringify({protocol, manifest, schedule: schedule(), measurements: measure(snapshot)}, null, 2))
  console.log('Validated', schedule().length, 'sessions', protocol)
}

function one(row) {
  const {protocol, manifest} = JSON.parse(read(path.join(root, 'manifest.json')))
  assert.equal(digest(), protocol)
  const dir = path.join(root, row.id)
  const {input, storeMs} = prepare(dir, row)
  assert.deepEqual(input, manifest[row.id])
  const result = client(dir, row.model, 240, () => prompt(dir, row))
  assert.deepEqual(inputs(dir, row), input)
  write(path.join(dir, 'trial.json'), JSON.stringify({row, result, storeMs, lookups: logs(dir)}))
}

async function series() {
  const rows = schedule()
  for (let i = 0; i < rows.length; i += 4) {
    const jobs = []
    for (const row of rows.slice(i, i + 4)) {
      const dir = path.join(root, row.id)
      if (fs.existsSync(dir)) {
        assert(['ok', 'timeout'].includes(JSON.parse(read(path.join(dir, 'trial.json'))).result.status))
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
else if (action === 'trial') one(schedule().find(r => r.id === trial))
else if (action === 'series') series().catch(error => {
  console.error(error)
  process.exitCode = 1
})
else throw new Error('Use check DIR, trial DIR ID or series DIR')
