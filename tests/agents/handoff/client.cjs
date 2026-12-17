const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {createHash} = require('node:crypto')
const {execFileSync, spawnSync} = require('node:child_process')

const file = name => path.join(__dirname, name)
const read = name => fs.readFileSync(name, 'utf8')
const write = (name, data) => fs.writeFileSync(name, data)
const hash = data => createHash('sha256').update(data).digest('hex')
const run = (cwd, command, ...args) => execFileSync(command, args, {cwd, encoding: 'utf8'})
const table = name => read(file(name + '.tsv')).trimEnd().split('\n').map(l => l.split('\t'))
const questions = new Map(table('questions'))
const models = ['gpt-6.3-astra', 'gpt-6.2-sol']
const scope = 'Work read-only inside this checkout. Only inspect the supplied inputs and their local Git history. Do not access global skills, parent directories, other projects, the network or other agents. Use shell commands and Node for analysis. Do not create files.'
const definitions = 'The incident covers one window of upload traffic. Base measurements only on the incident export or a saved analysis of that window. If the evidence is unavailable, state what cannot be determined and how to measure it. Never invent results.'

process.umask(0o077)
process.env.GIT_CONFIG_NOSYSTEM = '1'
process.env.GIT_CONFIG_GLOBAL = '/dev/null'

function checkout(dir, snapshot) {
  fs.mkdirSync(dir)
  for (const name of ['home', 'tmp', 'data']) fs.mkdirSync(path.join(dir, name))
  const repo = path.join(dir, 'repo')
  fs.mkdirSync(repo)
  require('./workload.cjs').sample(repo)
  if (snapshot) fs.cpSync(snapshot, path.join(repo, 'export'), {recursive: true})
  return repo
}

function client(dir, model, limit, prompt, options = {}) {
  const repo = options.repo || path.join(dir, 'repo')
  const env = {...process.env, CODEX_HOME: process.env.CODEX_HOME || path.join(os.homedir(), '.codex'),
    HOME: path.join(dir, 'home'), TMPDIR: path.join(dir, 'tmp'), XDG_DATA_HOME: options.data || path.join(dir, 'data')}
  for (const key of ['CODEX_THREAD_ID', 'CODEX_SESSION_ID', 'GIT_DIR', 'GIT_INDEX_FILE', 'GIT_WORK_TREE']) delete env[key]
  const start = performance.now()
  const message = prompt()
  write(path.join(dir, 'prompt'), message)
  const answer = path.join(dir, 'answer')
  const r = spawnSync('timeout', ['-k', '10', String(limit), 'codex', 'exec', '--ephemeral', '--json',
    '--ignore-user-config', '--disable', 'plugins', '--disable', 'shell_snapshot', '--sandbox', 'workspace-write',
    '--model', model, '-c', 'model_reasoning_effort="' + (options.effort || 'medium') + '"', '-c', 'web_search="disabled"',
    ...(options.writable ? ['--add-dir', env.XDG_DATA_HOME] : []),
    ...(options.outputSchema ? ['--output-schema', options.outputSchema] : []),
    '-c', 'project_doc_max_bytes=0', '--output-last-message', answer, '-'],
    {cwd: repo, input: message, env, encoding: 'utf8', maxBuffer: 32 * 1024 * 1024})
  const seconds = Math.round(performance.now() - start) / 1000
  if (r.error) throw r.error
  write(path.join(dir, 'stderr'), r.stderr)
  const events = r.stdout.trimEnd().split('\n').filter(Boolean).map(JSON.parse)
  const commands = events.filter(e => e.type === 'item.completed' && e.item.type === 'command_execution').map(e => e.item)
  const turns = events.filter(e => e.type === 'turn.completed')
  const status = r.status === 124 ? 'timeout' : r.status === 0 && turns.length === 1 && fs.existsSync(answer) ? 'ok' : 'error'
  const result = {model, status, seconds, calls: commands.length, usage: turns[0]?.usage,
    git: run(repo, 'git', 'rev-parse', 'HEAD').trim(), changes: run(repo, 'git', 'status', '--porcelain', '-uall')}
  write(path.join(dir, 'commands.json'), JSON.stringify(commands.map(c => c.command)))
  write(path.join(dir, 'result.json'), JSON.stringify(result, null, 2))
  console.log(path.basename(dir), model, status, seconds, commands.length)
  if (status === 'error') throw new Error(events.at(-1)?.error?.message || 'Inspect private stderr')
  if (!options.writable) assert.equal(result.changes, '')
  if (options.observe) options.observe(commands)
  return result
}

module.exports = {read, write, hash, file, run, table, models, questions, scope, definitions, checkout, client}
