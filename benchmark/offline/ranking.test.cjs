const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {test} = require('node:test')
const {initProject, writeRecord, filler} = require('./cases.cjs')
const {withTemp} = require('./run.cjs')
const {environment} = require('./methods.cjs')

const binary = path.resolve(process.env.LOREBIN_BIN || 'zig-out/bin/lorebin')

function fixture(home, count) {
  const cwd = path.join(home, 'store')
  const env = environment(home)
  const run = (...args) => execFileSync(binary, args, {cwd, env, encoding: 'utf8'})
  const recall = (...args) => run('recall', '--local', '--json', ...args)
  initProject(cwd)
  for (let i = 1; i <= count; i++) writeRecord(cwd, filler(i), i)
  run('sync')
  return {cwd, cache: path.join(cwd, '.lorebin/cache'), run, recall}
}

test('reading an older index leaves it untouched until sync enables ranking reuse', () => withTemp(home => {
  const {DatabaseSync} = require('node:sqlite')
  const {cache, run, recall} = fixture(home, 1)
  const file = path.join(cache, 'index.sqlite')
  const db = new DatabaseSync(file)
  try {
    db.exec('DROP TABLE generation; PRAGMA user_version = 25')
    const snapshot = fs.readFileSync(file)
    const first = recall('trial', '--read-only')
    assert.equal(JSON.parse(first).result.matches[0].record.id, filler(1).id)
    assert.equal(recall('trial'), first)
    assert.deepEqual(fs.readFileSync(file), snapshot)
    run('sync')
    assert.equal(db.prepare('SELECT length(token) AS size FROM generation').get().size, 16)
    assert.equal(recall('trial'), first)
  } finally {
    db.close()
  }
}))

test('local recall reuses only rankings for this query and index snapshot', () => withTemp(home => {
  const {cwd, cache, run, recall} = fixture(home, 1120)
  const slots = () => fs.readdirSync(cache).filter(name => name.startsWith('recall-'))
  const question = 'worker trial memory network Slack'
  const first = recall(question, '--expand', '--read-only')
  assert.deepEqual(slots(), [])
  const {result} = JSON.parse(first)
  assert(result.weak && result.unmatched.includes('Slack') && result.leads.length)
  assert.equal(recall(question, '--expand'), first)
  assert.equal(slots().length, 1)
  const slot = path.join(cache, slots()[0])
  const plan = fs.readFileSync(slot)
  assert(!plan.includes('Slack'))
  assert(!plan.includes(result.matches[0].record.title))
  fs.utimesSync(slot, 1, 1)
  const saved = fs.statSync(slot).mtimeMs
  assert.equal(recall(question, '--expand'), first)
  assert.equal(fs.statSync(slot).mtimeMs, saved)
  fs.writeFileSync(slot, plan.subarray(0, plan.length - 1))
  assert.equal(recall(question, '--expand', '--read-only'), first)
  assert.equal(fs.statSync(slot).size, plan.length - 1)
  assert.equal(recall(question, '--expand'), first)
  assert.deepEqual(fs.readFileSync(slot), plan)
  for (const flags of [['--titles'], ['--brief'], ['--limit', '7'], ['--expand', '--max-bytes', '120'], ['--max-bytes', '0']]) {
    const expected = recall(question, ...flags, '--read-only')
    assert.equal(recall(question, ...flags), expected)
    assert.equal(recall(question, ...flags), expected)
  }
  assert.equal(recall(question, '--expand'), first)
  const input = path.join(cwd, 'trial.log')
  fs.writeFileSync(input, 'before')
  const id = run('add', 'Worker trial memory and network report in Slack', '--type', 'note',
    '--verified', 'now', '--input', 'trial.log', '--message', 'The worker posted memory reports in Slack.').trim()
  const changed = JSON.parse(recall(question, '--expand')).result
  assert.equal(changed.matches[0].record.id, id)
  assert(!changed.weak)
  assert.deepEqual(JSON.parse(recall(question, '--expand')).result, changed)
  assert.notEqual(changed.matches[0].check.status, 'changed')
  fs.writeFileSync(input, 'after')
  assert.equal(JSON.parse(recall(question, '--expand')).result.matches[0].check.status, 'changed')
  const facts = JSON.parse(recall(question, '--type', 'fact')).result.matches
  assert(facts.length && facts.every(match => match.record.type === 'fact'))
  const file = path.join(cwd, '.lorebin/records', id, 'RECORD.md')
  fs.writeFileSync(file, fs.readFileSync(file, 'utf8').replaceAll('Slack', 'email'))
  fs.writeFileSync(path.join(cache, 'index.pending'), '')
  const refreshed = JSON.parse(recall(question, '--expand')).result
  assert(refreshed.weak && refreshed.unmatched.includes('Slack'))
  assert.deepEqual(JSON.parse(recall(question, '--expand')).result, refreshed)
}))
