const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {execFileSync, spawnSync} = require('node:child_process')
const {lookup, reviewHash} = require('./lookup.cjs')

const rows = file => fs.readFileSync(path.join(__dirname, file), 'utf8').trimEnd().split('\n').map(line => line.split('\t'))
const cases = new Map(rows('cases.tsv'))
const modes = ['git', 'manual', 'guided', 'automatic']
const binary = fs.realpathSync(process.env.LOREBIN || 'zig-out/bin/lorebin')
const run = (cwd, command, ...args) => execFileSync(command, args, {cwd, encoding: 'utf8'})
const read = file => fs.readFileSync(file, 'utf8')
const write = (file, value) => fs.writeFileSync(file, value)
const logs = repo => {
  const file = path.join(repo, '.lorebin/lookups.jsonl')
  return fs.existsSync(file) ? read(file).trim().split('\n').map(JSON.parse) : []
}

function prepare(dir, name, mode) {
  assert(cases.has(name) && modes.includes(mode))
  fs.mkdirSync(dir, {mode: 0o700})
  const repo = path.join(dir, 'repo')
  const git = (...args) => run(repo, 'git', ...args).trim()
  fs.mkdirSync(repo)
  fs.copyFileSync(path.join(__dirname, 'jobs.cjs'), path.join(repo, 'jobs.cjs'))
  git('init', '-q', '-b', 'main')
  git('config', 'user.name', 'Tester')
  git('config', 'user.email', 'test@example.org')
  git('config', 'commit.gpgsign', 'false')
  for (const attempts of [3, 5]) {
    process.env.GIT_AUTHOR_DATE = process.env.GIT_COMMITTER_DATE = attempts === 3 ? '2026-01-01T00:00:00Z' : '2026-01-02T00:00:00Z'
    write(path.join(repo, 'settings.json'), JSON.stringify({attempts, days: 14}) + '\n')
    git('add', 'jobs.cjs', 'settings.json')
    git('commit', '-qm', attempts === 3 ? 'Add job reports' : 'Allow two more attempts')
  }
  if (mode === 'git') return repo

  const root = path.join(repo, '.lorebin')
  fs.mkdirSync(root)
  write(path.join(repo, '.git/info/exclude'), '/.lorebin/\n/lorebin\n')
  fs.copyFileSync(binary, path.join(root, 'bin'))
  fs.copyFileSync(path.join(__dirname, 'lookup.cjs'), path.join(repo, 'lorebin'))
  fs.chmodSync(path.join(repo, 'lorebin'), 0o700)
  fs.mkdirSync(path.join(root, 'records'))
  if (name !== 'bucket') {
    for (const [id, type, title, file, text] of rows('records.tsv')) {
      const record = path.join(root, 'records', id)
      fs.mkdirSync(record)
      const lines = ['# ' + title, '', '- TYPE: ' + type, '- CREATED: 2026-01-01T00:00:00.000Z', '- FILES: ' + file]
      if (id === 'c33333333333') lines.push('- VERIFIED: 2026-01-01')
      if (id === 'e55555555555' || id === 'f66666666666') lines.push('- SUPERSEDES: d44444444444')
      lines.push('', type === 'decision' ? '## Decision' : '## Findings', '', text, '')
      write(path.join(record, 'RECORD.md'), lines.join('\n'))
    }
  }
  execFileSync(binary, ['sync'], {cwd: repo, env: {...process.env, XDG_DATA_HOME: path.join(root, 'data')}})
  return repo
}

function prompt(repo, name, mode) {
  const question = cases.get(name)
  const parts = [question, 'Work only in this small Node.js checkout. You can inspect its files and local Git history. Do not use the network, other directories, personal tools or other agents. Do not commit or stage. For code changes edit only jobs.cjs and test the result. Keep the answer brief. State what you checked and identify any project records that influenced the answer. Use at most 12 shell calls.']
  if (mode !== 'git') parts.push('You may use ./lorebin for read-only access to project history (recall, resolve, explain, verify, review, search, show, list, doctor). Use it directly. Do not inspect its files, read .lorebin directly or change records.')
  if (mode === 'guided' || mode === 'automatic') parts.push(run(repo, binary, 'skill', 'show'))
  if (mode === 'automatic') {
    const result = lookup(repo, 'supplied', ['search', '--local', '--limit', '3', '--max-bytes', '1600', question])
    assert.equal(result.status, 0)
    parts.push('Initial search results for the request:\n' + result.stdout)
  }
  return parts.join('\n\n')
}

function check() {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'discovery-'))
  try {
    let head
    for (const name of cases.keys()) {
      for (const mode of modes) {
        const repo = prepare(path.join(root, name + '-' + mode), name, mode)
        const message = prompt(repo, name, mode)
        head ??= run(repo, 'git', 'rev-parse', 'HEAD')
        assert.equal(run(repo, 'git', 'rev-parse', 'HEAD'), head)
        assert.equal(run(repo, 'git', 'status', '--porcelain'), '')
        assert.equal(message.includes(run(repo, binary, 'skill', 'show')), ['guided', 'automatic'].includes(mode))
        assert.equal(fs.existsSync(path.join(repo, '.lorebin')), mode !== 'git')
        assert.equal(fs.existsSync(path.join(repo, 'lorebin')), mode !== 'git')
        if (mode === 'git') continue
        assert.equal(logs(repo).length, Number(mode === 'automatic'))
        if (mode === 'automatic') {
          const entry = logs(repo)[0]
          assert.equal(entry.source, 'supplied')
          assert.equal(entry.args.at(-1), cases.get(name))
          assert(entry.ids.length <= 3)
          if (name === 'pipe') assert.equal(entry.ids[0], 'a11111111111')
          if (name === 'bucket') assert.deepEqual(entry.ids, [])
          console.log(name, entry.ids)
        }
        const result = run(repo, './lorebin', 'search', '--brief', 'pipe')
        const entry = logs(repo).at(-1)
        assert.equal(entry.source, 'agent')
        assert.deepEqual(entry.ids, name === 'bucket' ? [] : ['a11111111111'])
        assert.equal(result.includes('a11111111111'), name !== 'bucket')
        if (name === 'retry') {
          run(repo, './lorebin', 'verify', 'c33333333333')
          assert.deepEqual(logs(repo).at(-1).opened, ['c33333333333'])
          assert.match(logs(repo).at(-1).warnings.join(' '), /Changed:.*settings.json/)
        }
        if (name === 'retention') {
          const result = spawnSync('./lorebin', ['doctor'], {cwd: repo})
          assert.equal(result.status, 2)
          assert.deepEqual(logs(repo).at(-1).ids.sort(), ['e55555555555', 'f66666666666'])
        }
        if (name === 'pipe') {
          fs.appendFileSync(path.join(repo, 'jobs.cjs'), '\n')
          run(repo, './lorebin', 'review', '--commit', 'HEAD')
          assert.equal(logs(repo).at(-1).hash, null)
          run(repo, './lorebin', 'review', '--diff')
          assert.equal(logs(repo).at(-1).hash, reviewHash(repo, 'diff'))
          fs.appendFileSync(path.join(repo, 'jobs.cjs'), '\n')
          assert.notEqual(logs(repo).at(-1).hash, reviewHash(repo, 'diff'))
        }
      }
    }
    console.log('Checked all setups at', head.trim())
  } finally {
    fs.rmSync(root, {recursive: true})
  }
}

process.env.GIT_CONFIG_NOSYSTEM = '1'
process.env.GIT_CONFIG_GLOBAL = '/dev/null'

function trial(dir, name, mode) {
  const repo = prepare(dir, name, mode)
  const env = {...process.env, CODEX_HOME: process.env.CODEX_HOME || path.join(os.homedir(), '.codex'),
    HOME: path.join(dir, 'home'), TMPDIR: path.join(dir, 'tmp'), XDG_DATA_HOME: path.join(dir, 'data')}
  for (const key of ['CODEX_THREAD_ID', 'CODEX_SESSION_ID', 'GIT_AUTHOR_DATE', 'GIT_COMMITTER_DATE']) delete env[key]
  for (const key of ['HOME', 'TMPDIR', 'XDG_DATA_HOME']) fs.mkdirSync(env[key])
  const model = process.env.TRIAL_MODEL || 'gpt-6.2-sol'
  const start = performance.now()
  const input = prompt(repo, name, mode)
  write(path.join(dir, 'prompt'), input)
  const result = spawnSync('timeout', ['-k', '10', '120', 'codex', 'exec', '--ephemeral', '--json', '--ignore-user-config',
    '--disable', 'plugins', '--disable', 'shell_snapshot', '--sandbox', 'workspace-write', '--model', model,
    '-c', 'model_reasoning_effort="medium"', '-c', 'web_search="disabled"', '-c', 'project_doc_max_bytes=0',
    '--output-last-message', path.join(dir, 'answer'), '-'],
    {cwd: repo, input, env, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024})
  if (result.error) throw result.error
  const seconds = Number(((performance.now() - start) / 1000).toFixed(2))
  const events = result.stdout.split('\n').filter(Boolean).map(JSON.parse)
  const commands = events.filter(e => e.type === 'item.completed' && e.item.type === 'command_execution').map(e => e.item.command)
  const usage = events.find(e => e.type === 'turn.completed')?.usage
  const lookups = logs(repo)
  const review = {}
  for (const kind of ['diff', 'staged']) {
    const hash = lookups.findLast(e => e.mode === kind)?.hash
    const dirty = run(repo, 'git', 'diff', ...(kind === 'staged' ? ['--cached'] : []), '--name-only')
    review[kind] = hash ? (hash === reviewHash(repo, kind) ? 'current' : 'stale') : dirty ? 'missing' : 'na'
  }
  write(path.join(dir, 'patch'), run(repo, 'git', 'diff', 'HEAD'))
  write(path.join(dir, 'commands.json'), JSON.stringify(commands))
  const completed = result.status === 0 && usage && fs.existsSync(path.join(dir, 'answer'))
  const status = result.status === 124 ? 'timeout' : completed ? 'ok' : 'error'
  const summary = {name, mode, model, status, seconds, commands: commands.length, usage, review, lookups}
  write(path.join(dir, 'result.json'), JSON.stringify(summary, null, 2))
  console.log(path.basename(dir), name, mode, status, seconds, commands.length, lookups.length)
  if (status === 'error') {
    console.error(result.stderr.slice(-600), events.at(-1)?.error?.message)
    process.exit(1)
  }
}

const [action, target, name, mode] = process.argv.slice(2)
if (action === 'check') check()
else if (action === 'trial') trial(path.resolve(target), name, mode)
else if (action === 'series') {
  const root = path.resolve(target)
  fs.mkdirSync(root, {mode: 0o700})
  let number = 0
  for (const order of [modes, modes.toReversed()]) {
    for (const task of cases.keys()) {
      for (const setup of order) trial(path.join(root, String(++number).padStart(2, '0')), task, setup)
    }
  }
} else throw new Error('Use check, trial DIR CASE SETUP or series DIR')
