const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {test} = require('node:test')
const {DatabaseSync} = require('node:sqlite')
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
  return {cwd, file: path.join(env.XDG_DATA_HOME, 'lorebin', 'index.sqlite'), run, recall}
}

test('a read-only search leaves an outdated index untouched until sync replaces it', () => withTemp(home => {
  const {file, run, recall} = fixture(home, 1)
  const db = new DatabaseSync(file)
  db.exec('PRAGMA user_version = 25')
  db.close()
  const snapshot = fs.readFileSync(file)
  const first = recall('trial', '--read-only')
  assert.equal(JSON.parse(first).result.matches[0].record.id, filler(1).id)
  assert.deepEqual(fs.readFileSync(file), snapshot)
  run('sync')
  const rebuilt = new DatabaseSync(file, {readOnly: true})
  try {
    assert.equal(rebuilt.prepare('SELECT length(token) AS size FROM i1_generation').get().size, 16)
    assert.equal(recall('trial'), first)
  } finally {
    rebuilt.close()
  }
}))

test('local recall reuses only rankings for this query and index snapshot', () => withTemp(home => {
  const {cwd, file: index, run, recall} = fixture(home, 1120)
  const db = new DatabaseSync(index)
  const slots = () => db.prepare('SELECT rowid, body FROM rankings').all()
  const question = 'worker trial memory network Slack'
  const first = recall(question, '--expand', '--read-only')
  assert.deepEqual(slots(), [])
  const {result} = JSON.parse(first)
  assert(result.weak && result.unmatched.includes('Slack') && result.leads.length)
  assert.equal(recall(question, '--expand'), first)
  assert.equal(slots().length, 1)
  const slot = slots()[0]
  const plan = Buffer.from(slot.body)
  assert(!plan.includes('Slack'))
  assert(!plan.includes(result.matches[0].record.title))
  assert.equal(recall(question, '--expand'), first)
  assert.deepEqual(slots(), [slot])
  db.prepare('UPDATE rankings SET body=?').run(plan.subarray(0, plan.length - 1))
  assert.equal(recall(question, '--expand', '--read-only'), first)
  assert.equal(slots()[0].body.length, plan.length - 1)
  assert.equal(recall(question, '--expand'), first)
  assert.deepEqual(Buffer.from(slots()[0].body), plan)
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
  db.exec('UPDATE partitions SET pending=1')
  db.close()
  const refreshed = JSON.parse(recall(question, '--expand')).result
  assert(refreshed.weak && refreshed.unmatched.includes('Slack'))
  assert.deepEqual(JSON.parse(recall(question, '--expand')).result, refreshed)
}))
