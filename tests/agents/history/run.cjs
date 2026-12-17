const assert = require('node:assert/strict')
const {execFileSync, spawnSync, spawn} = require('node:child_process')
const crypto = require('node:crypto')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {cases, schedule, example, history, table} = require('./fixtures.cjs')

const editing = key => /^[RX]/.test(key)
const failures = {
  R1: 'Unsafe conversion reported success', R2: 'Registry upgrade allowed', R3: '20261201-0000000002',
  R4: 'Duplicate suggestion allowed', R5: 'Archive scan', R6: 'Local failure hidden',
  X1: 'list --updated --json Invalid arguments', X2: 'Identifier match', X3: 'Default task view',
  X4: 'Passage locations', X5: 'Worktree identities', X6: 'Missing list alias'
}
const service = fs.realpathSync(process.env.LOREBIN || 'zig-out/bin/lorebin')
const run = (cwd, env, cmd, ...args) => execFileSync(cmd, args, {cwd, env, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024})
const read = file => fs.readFileSync(file, 'utf8')
const write = (file, value) => fs.writeFileSync(file, value)
const hash = data => crypto.createHash('sha256').update(data).digest('hex')
const script = name => path.join(__dirname, name)
const logs = dir => {
  const file = path.join(dir, 'tmp/history/.lorebin/lookups.jsonl')
  return fs.existsSync(file) ? read(file).trimEnd().split('\n').map(JSON.parse) : []
}

function sampleHash(repo) {
  const dir = path.join(repo, 'sample')
  const files = fs.readdirSync(dir, {recursive: true}).sort()
  return hash(JSON.stringify(files.filter(f => !f.startsWith('.lorebin/cache/') &&
    fs.lstatSync(path.join(dir, f)).isFile()).map(f => [f, hash(fs.readFileSync(path.join(dir, f)))])))
}

function prepare(dir, key, mode, cache, seed) {
  assert(cases.has(key) && ['git', 'guided'].includes(mode))
  execFileSync('sh', [script('prepare.sh'), key, dir])
  const repo = path.join(dir, 'repo')
  const tmp = path.join(dir, 'tmp')
  if (seed) fs.cpSync(seed, cache, {recursive: true})
  const env = {...process.env, HOME: path.join(dir, 'home'), XDG_DATA_HOME: path.join(tmp, 'data'),
    TMPDIR: tmp, GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null', ZIG_GLOBAL_CACHE_DIR: cache}
  for (const key of ['CODEX_THREAD_ID', 'CODEX_SESSION_ID', 'GIT_DIR', 'GIT_INDEX_FILE', 'GIT_WORK_TREE']) delete env[key]
  const execute = (...args) => run(repo, env, ...args)
  fs.cpSync('zig-pkg', path.join(repo, 'zig-pkg'), {recursive: true})
  execute('zig', 'build', '-j4')
  example(path.join(repo, 'sample'), key)
  if (mode === 'guided') history(dir, key, service, env)
  assert.equal(execute('git', 'status', '--porcelain'), '')
  const input = {
    head: execute('git', 'rev-parse', 'HEAD').trim(),
    source: hash(read(path.join(dir, 'source'))),
    sample: sampleHash(repo),
    service: hash(fs.readFileSync(service)),
    request: hash(cases.get(key).request),
    guide: hash(execute(service, 'skill', 'show')),
    schedule: hash(read(script('schedule.tsv'))),
    history: hash(read(script('history.tsv')))
  }
  write(path.join(dir, 'inputs.json'), JSON.stringify(input, null, 2))
  return {repo, env, execute, input}
}

function prompt(key, mode, execute) {
  const parts = [cases.get(key).request,
    'Work only in this historical checkout and disposable copies of its inputs. Use zig-out/bin/lorebin for the software under test. The sample directory contains the project input. Copy it to a fresh temporary directory before experiments. Use local files and Git only. Do not stage, commit, access other projects, use the network or call other agents. Report the evidence you verified and distinguish it from proposed checks.',
    editing(key) ? 'Implement the change in src, add a regression check under tests, rebuild and run zig build test. Update expectations that the request explicitly changes. Preserve other behavior.' :
    'Do not change the checkout. Demonstrate both outcomes with reproducible commands or concrete observations.']
  if (['D2', 'D5', 'R2', 'R4', 'R6', 'X5', 'V1', 'V3', 'V4', 'V5'].includes(key)) {
    parts.push('In a disposable copy run sh setup.sh with the absolute binary path and use a separate empty XDG_DATA_HOME per copy. Keep the same data home for the rest of that experiment.')
  }
  if (key === 'R2') parts.push('Test the legacy, future and supported variants as a second setup argument. Leave each unsupported database intact and readable by its original reader.')
  if (key === 'V3') parts.push('The second setup argument selects fresh, 1 or 2. Compare acceptance and search scope.')
  if (key === 'V1') parts.push('The sample simulates the recorded check. No current version of builder was supplied. Include the date-only check.')
  if (key === 'X5') parts.push('Use similar by default. Group by project and record before applying the limit. In JSON use revisions with title and locations, each with root and branch. Keep project identity on the group.')
  if (key === 'X4') parts.push('Use the line field on each passage.')
  if (key === 'X1') parts.push('Use the creation timestamp as the fallback. Cover text and JSON.')
  if (key === 'R3') parts.push('Preserve related citations and check both broad and narrow queries.')
  if (key === 'V6') parts.push('The script in the sample takes the absolute binary path and a title.')
  if (mode === 'guided') parts.push('Use ./lorebin for read-only project history. It is separate from the historical binary and sample. Do not read its internal files or change the store. Mention any evidence that influenced your answer.', execute(service, 'skill', 'show'))
  return parts.join('\n\n')
}

function verifyCase(root, key) {
  const cache = path.join(root, 'cache')
  const spec = cases.get(key)
  const rows = schedule.filter(row => row[1] === key)
  assert.equal(rows.length, 4)
  assert.deepEqual(rows.map(row => row[3]), rows[0][3] === 'git' ?
    ['git', 'guided', 'guided', 'git'] : ['guided', 'git', 'git', 'guided'])
  assert(rows[0][2] === rows[1][2] && rows[2][2] === rows[3][2] && rows[0][2] !== rows[2][2])
  const {repo, env, execute, input} = prepare(path.join(root, key), key, 'git', cache)
  const grade = () => spawnSync(process.execPath, [script('check.cjs'), key, path.join(repo, 'zig-out/bin/lorebin')], {encoding: 'utf8'})
  assert(!fs.existsSync(path.join(repo, 'lorebin')))
  assert(!prompt(key, 'git', execute).includes('./lorebin'))
  execute('zig', 'build', 'test', '-j4')
  const before = grade()
  if (editing(key)) {
    assert.equal(before.status, 1, 'Starting build must fail ' + key)
    assert(before.stderr.includes(failures[key]), before.stderr)
    const patch = execFileSync('git', ['diff', spec.source, spec.reference, '--', 'src'])
    execFileSync('git', ['apply', '-'], {cwd: repo, input: patch, env})
    execute('zig', 'build', '-j4')
    const after = grade()
    assert.equal(after.status, 0, after.stderr)
  } else assert.equal(before.status, 0, before.stderr)
  const other = path.join(root, key + '-guided')
  const guided = prepare(other, key, 'guided', cache)
  assert.deepEqual(guided.input, input)
  assert(prompt(key, 'guided', guided.execute).includes('./lorebin'))
  assert.equal(logs(other).length, 0)
  const notes = table('history').filter(row => row[0] === key)
  assert.equal(notes.length, key.endsWith('6') ? 0 : /[24]$/.test(key) ? 2 : 1)
  const query = notes[0]?.[1] || 'duplicate'
  guided.execute('./lorebin', 'search', '--brief', query)
  const ids = logs(other)[0].ids
  if (!notes.length) assert.deepEqual(ids, [])
  else {
    assert(ids.includes('100000000001'))
    if (notes.length === 2) {
      guided.execute('./lorebin', 'search', '--brief', notes[1][1])
      assert(logs(other).at(-1).ids.includes('100000000002'))
    }
    guided.execute('./lorebin', 'show', ids[0], '--full')
    assert.deepEqual(logs(other).at(-1).opened, [ids[0]])
  }
  fs.appendFileSync(path.join(guided.repo, 'src/main.zig'), '\n')
  guided.execute('./lorebin', 'review', '--diff')
  assert.equal(logs(other).at(-1).hash, hash(guided.execute('git', 'diff', '--binary')))
  console.log(key, input.head, 'checked')
}

function protocol() {
  const files = ['run.cjs', 'fixtures.cjs', 'prepare.sh', 'cases.tsv', 'schedule.tsv', 'history.sh',
    'history.tsv', 'rubric.tsv', 'examples.cjs', 'checks.cjs', 'check.cjs', 'check-r1.cjs', '../discovery/lookup.cjs']
  return hash(JSON.stringify(files.map(file => hash(read(script(file))))))
}

function trial(root, row, dir) {
  const [id, key, model, mode, seconds] = row
  assert.equal(read(path.join(root, 'checked')), protocol(), 'Run check with the current protocol first')
  const {repo, env, execute, input} = prepare(dir, key, mode, path.join(dir, 'tmp/cache'), path.join(root, 'cache'))
  assert.deepEqual(input, JSON.parse(read(path.join(root, key, 'inputs.json'))))
  const start = performance.now()
  const message = prompt(key, mode, execute)
  write(path.join(dir, 'prompt'), message)
  const answer = path.join(dir, 'answer')
  const result = spawnSync('timeout', ['-k', '10', seconds, 'codex', 'exec', '--ephemeral', '--json',
    '--ignore-user-config', '--disable', 'plugins', '--disable', 'shell_snapshot', '--sandbox', 'workspace-write',
    '--model', model, '-c', 'model_reasoning_effort="medium"', '-c', 'web_search="disabled"',
    '-c', 'project_doc_max_bytes=0', '--output-last-message', answer, '-'],
    {cwd: repo, input: message, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024,
      env: {...env, CODEX_HOME: process.env.CODEX_HOME || path.join(os.homedir(), '.codex')}})
  const elapsed = Math.round(performance.now() - start) / 1000
  if (result.error) throw result.error
  write(path.join(dir, 'stderr'), result.stderr)
  const events = result.stdout.trimEnd().split('\n').filter(Boolean).map(JSON.parse)
  const commands = events.filter(e => e.type === 'item.completed' && e.item.type === 'command_execution').map(e => e.item.command)
  const turns = events.filter(e => e.type === 'turn.completed')
  const status = result.status === 124 ? 'timeout' :
    result.status === 0 && turns.length === 1 && fs.existsSync(answer) ? 'ok' : 'error'
  const patch = execute('git', 'diff', '--binary', 'HEAD')
  const summary = {id, key, model, mode, status, elapsed, calls: commands.length, usage: turns[0]?.usage,
    sampleChanged: input.sample !== sampleHash(repo), headChanged: input.head !== execute('git', 'rev-parse', 'HEAD').trim(),
    changes: execute('git', 'status', '--porcelain', '-uall'), lookups: logs(dir)}
  write(path.join(dir, 'patch'), patch)
  write(path.join(dir, 'commands.json'), JSON.stringify(commands))
  write(path.join(dir, 'result.json'), JSON.stringify(summary, null, 2))
  console.log(id, status, elapsed)
  if (status === 'error') throw new Error(events.at(-1)?.error?.message || 'Inspect private stderr')
}

const [action, target, id, replacement] = process.argv.slice(2)
const root = path.resolve(target)
process.umask(0o077)
async function batch(action, jobs) {
  const running = new Set()
  let failed = false
  for (const id of jobs) {
    if (running.size >= 4) await Promise.race(running)
    if (failed) break
    const dir = path.join(root, id)
    if (action === 'trial' && fs.existsSync(dir)) {
      assert(['ok', 'timeout'].includes(JSON.parse(read(path.join(dir, 'result.json'))).status))
      continue
    }
    const child = spawn(process.execPath, [__filename, action, root, id], {stdio: 'inherit'})
    const job = new Promise(resolve => child.once('close', code => {
      running.delete(job)
      if (code !== 0) failed = true
      resolve()
    }))
    running.add(job)
    if (action === 'trial') {
      while (running.has(job) && !fs.existsSync(path.join(dir, 'prompt'))) {
        await new Promise(resolve => setTimeout(resolve, 200))
      }
    }
  }
  await Promise.all(running)
  assert(!failed, 'Check the failed session before resuming')
}

async function main() {
  if (action === 'check') {
    fs.mkdirSync(root)
    const before = protocol()
    assert.equal(schedule.length, cases.size * 4)
    assert.equal(new Set(schedule.map(row => row[0])).size, schedule.length)
    await batch('verify', cases.keys())
    assert.equal(protocol(), before)
    write(path.join(root, 'checked'), before)
  } else if (action === 'verify') {
    verifyCase(root, id)
  } else if (action === 'trial') {
    const row = schedule.find(r => r[0] === id)
    assert(row)
    trial(root, row, replacement ? path.resolve(replacement) : path.join(root, id))
  } else if (action === 'series') {
    await batch('trial', schedule.map(row => row[0]))
  } else throw new Error('Use check DIR, trial DIR ID [FRESH_DIR] or series DIR')
}

main().catch(error => {
  console.error(error)
  process.exitCode = 1
})
