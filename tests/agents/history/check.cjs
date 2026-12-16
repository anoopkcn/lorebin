const assert = require('node:assert/strict')
const {execFileSync, spawnSync} = require('node:child_process')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {record, example} = require('./fixtures.cjs')

const [, , key, executable] = process.argv
const bin = fs.realpathSync(executable)
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'history-case-'))
const env = {PATH: process.env.PATH, HOME: root, XDG_DATA_HOME: path.join(root, 'data'), GIT_CONFIG_NOSYSTEM: '1', LC_ALL: 'C'}

function command(cwd, status, ...args) {
  const result = spawnSync(bin, args, {cwd, env, encoding: 'utf8', timeout: 30000})
  if (result.error) throw result.error
  assert.equal(result.status, status, args.join(' ') + ': ' + result.stderr)
  return JSON.parse(result.stdout).result
}

function fork() {
  const dir = path.join(root, 'review')
  const {left, right} = example(dir, 'D4')
  const issues = command(dir, 2, 'doctor', '--json')
  assert.equal(issues.length, 1)
  assert.match(issues[0].reason, /competing current decision/)
  const list = () => command(dir, 0, 'list', '-t', 'decision', '--json')
  assert.deepEqual(list().map(r => [r.id, r.conflicts_with]).sort(), [[left, right], [right, left]])
  const one = record(dir, 44, 'decision', 'Later West review', ['SUPERSEDES: ' + left])
  assert.match(command(dir, 2, 'doctor', '--json')[0].reason, /competing current decision/)
  const merged = record(dir, 45, 'decision', 'Agreed release rule', ['SUPERSEDES: ' + one, 'SUPERSEDES: ' + right])
  assert.deepEqual(command(dir, 0, 'doctor', '--json'), [])
  execFileSync(bin, ['sync'], {cwd: dir, env})
  assert.deepEqual(list().map(r => r.id), [merged])
}

function duplicates() {
  for (const [title, status, count] of [['Repair cache corruption', 4, 1], ['Bundle the installer', 0, 2]]) {
    const dir = path.join(root, String(count))
    example(dir, 'V6')
    const list = () => command(dir, 0, 'list', '--all', '--json')
    const before = list()
    assert.equal(before.length, 1)
    const result = spawnSync('sh', ['preview.sh', bin, title], {cwd: dir, env, encoding: 'utf8', timeout: 15000})
    assert.equal(result.status, status, result.stderr)
    const after = list()
    assert.equal(after.length, count)
    if (status) assert.deepEqual(after, before)
    else assert(after.some(r => r.id === result.stdout.trim() && r.title === title))
  }
}

function ranking() {
  const dir = path.join(root, 'policy')
  const {primary, proposal, note, old, update} = example(dir, 'R3')
  const hits = (...args) => command(dir, 0, 'search', ...args, '--json').matches.map(m => m.record.id)
  const linked = hits('amber')
  assert.equal(linked[0], primary)
  assert(linked.includes(proposal) && linked.includes(note))
  assert.deepEqual(hits('violet'), [proposal, primary])
  assert.deepEqual(hits('cobalt'), [update, old])
  const base = record(dir, 6, 'legacy-decision', 'Quartz policy', ['STATUS: APPROVED'])
  const draft = record(dir, 7, 'legacy-decision', 'Alternate policy', ['STATUS: In Review', 'SUPERSEDES: ' + base])
  assert.deepEqual(hits('quartz'), [base, draft])
  for (let i = 10; i < 170; i++) record(dir, i, 'legacy-note', 'Archive snapshots ' + i)
  for (const query of ['snapshots', 'snapshots unfindableword']) {
    const result = hits(query, '--file', 'retention.zig')
    assert.equal(result[0], primary)
    assert(result.includes(proposal))
  }
}

try {
  if (key === 'R1') execFileSync(process.execPath, [path.join(__dirname, 'check-r1.cjs'), bin], {env, stdio: 'inherit'})
  else if (key === 'R3') ranking()
  else if (key === 'D4') fork()
  else if (key === 'V6') duplicates()
  else throw new Error('Expected R1, R3, D4 or V6 and a binary path')
} finally {
  fs.rmSync(root, {recursive: true, force: true})
}
