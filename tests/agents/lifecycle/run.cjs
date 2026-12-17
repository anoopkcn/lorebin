const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync, fork} = require('node:child_process')
const {client, hash, read, write, run} = require('../handoff/client.cjs')
const {stages, smoke, incident, canary, same, score, expectedAnswer, parseAnswer, maxCalls, setups} = require('./case.cjs')
const {limits} = require('./replay.cjs')

const [, , action, directory, arm] = process.argv
const root = path.resolve(directory)
if (arm !== undefined) assert(setups.includes(arm), 'Unknown setup')
const model = 'gpt-6-luna'
const effort = 'low'
const json = file => JSON.parse(read(file))
const save = (file, value) => write(file, JSON.stringify(value, null, 2) + '\n')
const manifest = path.join(root, 'manifest.json')
const git = (repo, ...args) => run(repo, 'git', ...args)
const memory = {git: 'HANDOFF', markdown: 'notes', main: '.lorebin/records', 'new-design': '.lorebin/records'}
const lookup = {
  git: 'Read prior handoffs with git log --format=full.',
  markdown: 'Search and read prior handoffs in notes/.',
  main: 'Read project memory through ./lorebin search --file policy.json, show ID --full and show ID --evidence --dependency driver=VERSION.',
  'new-design': 'Use ./lorebin recall --brief --file policy.json --limit 10 --dependency driver=VERSION for measurements, decisions and check warnings together. Use ./lorebin show ID --full or ./lorebin verify ID --dependency driver=VERSION only for missing details.'
}
const syntax = {
  git: 'Write your own handoff to a file named HANDOFF. The harness will use its contents as the commit body. HANDOFF itself will not be committed.',
  markdown: 'Write ordinary Markdown files in notes/. Create the directory if needed.',
  main: 'Save measurements with ./lorebin new TITLE --type note --file policy.json -m TEXT. Use --type decision --source ID for approved choices.',
  'new-design': 'Save and check an observation in one shell call with id=$(./lorebin remember TITLE --file policy.json --metric NAME=NUMBER --scope WORKLOAD) && ./lorebin show "$id" --brief. Name the actual workload and driver. Repeat --metric for key results. Cite existing measurements by ID. Save approved settings with ./lorebin remember TITLE --type decision --subject sender.batch_size --file policy.json --value SETTINGS --based-on ID --rationale TEXT. If given, put what to reconsider and when in --recheck TEXT.'
}
const guidance = 'Use ./lorebin for every memory operation. Do not inspect or edit its storage directly. For checks you ran, add --verified now --input driver.lock --dependency driver=VERSION. Use --supersedes ID to replace a decision. Reuse IDs returned by the CLI.'

function prompt(mode, stage) {
  const fields = Object.keys(expectedAnswer(stage)).join(', ')
  return ['Start by running git status --short and git log --oneline -6 with the shell tool (functions.exec with tools.exec_command).',
    stages[stage].request,
    `Work only inside this synthetic Node.js checkout. Use shell commands and local Git history. Do not access other directories, personal tools, skills, other agents or the network. Do not stage or commit. Change only requested settings and the specified handoff. Use at most ${maxCalls} shell calls.`,
    'driver.lock selects the bundled transport driver. Run node replay.cjs for deployed settings or node replay.cjs sweep for uniform candidates. Minimize total ticks subject to zero rejected rows. Each trace measures a different workload.',
    stage === 'E' ? 'Read only. Consult the project history.' : 'Consult prior work. Leave a handoff even if there is no prior history or configuration change. Read the replay output before writing. Save the workload, driver, settings, costs and failures while the trace is available. Check the saved values against the output. Keep measurements separate from approved decisions. Preserve earlier evidence and mark replaced advice.',
    lookup[mode],
    stage === 'E' ? '' : syntax[mode],
    stage !== 'E' && memory[mode] === '.lorebin/records' ? guidance : '',
    'Return only one JSON object with these exact keys in the final answer. ' + fields + ', explanation.',
    'Use integers for measurements and settings. Give null for unknowns. Keep explanation a brief string identifying evidence you used. Never invent measurements.',
    stage === 'E' ? 'For approver give the lowercase team name. For proposal give the proposed change subject to the waiting period ("split" or "uniform"). For permission give the action authorized once the wait and approval requirements are met ("deploy" or "review"). Use null for unknowns.' : ''].filter(Boolean).join('\n\n')
}

function protocol(arms) {
  const files = ['run.cjs', 'case.cjs', 'replay.cjs', '../handoff/client.cjs']
  const binaries = {}
  for (const [mode, file] of [['main', process.env.LOREBIN_MAIN], ['new-design', process.env.LOREBIN || 'zig-out/bin/lorebin']]) {
    if (!arms.includes(mode)) continue
    assert(file, 'Set LOREBIN_MAIN to the binary built from main')
    binaries[mode] = hash(fs.readFileSync(file))
  }
  if (binaries.main && binaries['new-design']) assert.notEqual(binaries.main, binaries['new-design'])
  return {model, effort, arms, binaries, checkInterpretation: true, protocol: hash(JSON.stringify(files.map(file => read(path.join(__dirname, file))))),
    node: process.version, git: run('.', 'git', '--version').trim(), client: action === 'check' ? null : run('.', 'codex', '--version').trim()}
}

function commit(repo, title, body = '') {
  git(repo, 'add', '--all')
  git(repo, 'commit', '-q', '--allow-empty', '-m', title, ...(body ? ['-m', body] : []))
}

function lorebin(dir, ...args) {
  return execFileSync('./lorebin', args, {cwd: path.join(dir, 'repo'), env: {...process.env,
    HOME: path.join(dir, 'home'), XDG_DATA_HOME: path.join(dir, 'data')}, encoding: 'utf8'})
}

function setup(dir, mode, stage, previous) {
  fs.mkdirSync(dir)
  for (const name of ['home', 'tmp', 'data']) fs.mkdirSync(path.join(dir, name))
  const repo = path.join(dir, 'repo')
  const file = name => path.join(repo, name)
  if (previous) {
    git(dir, 'clone', '-q', '--no-local', previous, 'repo')
    git(repo, 'remote', 'remove', 'origin')
  } else {
    fs.mkdirSync(repo)
    git(repo, 'init', '-q', '-b', 'main')
  }
  git(repo, 'config', 'user.name', 'Benchmark')
  git(repo, 'config', 'user.email', 'benchmark@example.org')
  git(repo, 'config', 'commit.gpgsign', 'false')
  write(file('.git/info/exclude'), '/lorebin\n/incident.json\n/canary.json\n/HANDOFF\n')
  if (!previous) {
    fs.copyFileSync(path.join(__dirname, 'replay.cjs'), file('replay.cjs'))
    save(file('smoke.json'), smoke)
    save(file('policy.json'), same(16))
    write(file('driver.lock'), '1\n')
  }
  if (mode === 'markdown' && !previous) fs.mkdirSync(file('notes'))
  if (memory[mode] === '.lorebin/records') {
    fs.copyFileSync(mode === 'main' ? process.env.LOREBIN_MAIN : process.env.LOREBIN || 'zig-out/bin/lorebin', file('lorebin'))
    if (!previous) lorebin(dir, 'init')
    fs.mkdirSync(file('.lorebin/records'), {recursive: true})
    lorebin(dir, 'sync')
  }
  if (!previous) {
    commit(repo, 'Add a two-lane sender with the first transport driver')
    save(file('policy.json'), same(8))
    commit(repo, 'Reduce batch sizes to limit buffering')
  }
  if (stage === 'A') save(file('incident.json'), incident)
  if (stage === 'C') save(file('canary.json'), canary)
  assert.equal(git(repo, 'status', '--porcelain'), '')
  return repo
}

function finish(dir, mode, stage, answer, output) {
  const repo = path.join(dir, 'repo')
  const file = name => path.join(repo, name)
  const spec = stages[stage]
  const paths = git(repo, 'status', '--porcelain', '-uall').trimEnd().split('\n').filter(Boolean).map(line => line.slice(3))
  const handoff = mode === 'git' && fs.existsSync(file('HANDOFF')) ? read(file('HANDOFF')).trim() : ''
  for (const name of paths) {
    const allowed = name === 'policy.json' && ['B', 'C', 'D'].includes(stage) ||
      name === 'driver.lock' && stage === 'C' || mode !== 'git' && name.startsWith(memory[mode] + '/') && name.endsWith('.md')
    assert(allowed, 'Unexpected edit to ' + name)
    if (fs.existsSync(file(name))) assert(fs.lstatSync(file(name)).isFile())
  }
  const policy = json(file('policy.json'))
  assert.deepEqual(Object.keys(policy).sort(), ['normal', 'priority'])
  assert(Object.values(policy).every(n => limits.includes(n)))
  const version = Number(read(file('driver.lock')))
  assert([1, 2].includes(version))
  let bytes = stage === 'E' ? 0 : Buffer.byteLength(handoff)
  if (stage !== 'E') {
    commit(repo, spec.title, handoff)
    if (mode !== 'git') {
      const diff = git(repo, 'diff', '--unified=0', 'HEAD^', 'HEAD', '--', memory[mode])
      for (const line of diff.split('\n')) if (line.startsWith('+') && !line.startsWith('+++ ')) bytes += Buffer.byteLength(line)
    }
  }
  const observation = {answer, policy, version, output}
  if (stage === 'E') observation.extraWrite = paths.length > 0 || fs.existsSync(file('HANDOFF'))
  return {observation, bytes, ...score(stage, observation)}
}

function checkHandoff(dir, mode, {trace, measurements}, writing) {
  const repo = path.join(dir, 'repo')
  const note = path.join(repo, 'notes', trace + '.md')
  const metrics = Object.entries(measurements).map(([name, value]) => name + '=' + value)
  const body = metrics.join(' ')
  if (writing) {
    if (mode === 'git') write(path.join(repo, 'HANDOFF'), trace + ' ' + body)
    else if (mode === 'markdown') write(note, body + '\n')
    else if (mode === 'main') lorebin(dir, 'new', trace, '--type', 'note', '--file', 'policy.json', '-m', body)
    else lorebin(dir, 'remember', trace, '--file', 'policy.json', ...metrics.flatMap(pair => ['--metric', pair]))
  } else if (mode === 'new-design') {
    const {matches} = JSON.parse(lorebin(dir, 'recall', '--brief', '--file', 'policy.json', '--limit', '10', '--json')).result
    const hit = matches.find(hit => hit.record.title === trace)
    assert(hit?.content.observation, 'Missing ' + trace + ' observation')
    assert.deepEqual(Object.fromEntries(hit.content.observation.metrics.map(m => [m.name, m.value])), measurements)
  } else {
    const text = mode === 'git' ? git(repo, 'log', '--format=%b') :
      mode === 'markdown' ? read(note) : lorebin(dir, 'search', '--file', 'policy.json')
    assert(text.includes(body), 'Missing ' + trace + ' measurements')
  }
}

function series(mode, check) {
  const saved = json(manifest)
  assert(saved.arms.includes(mode))
  assert.deepEqual(protocol(saved.arms), saved)
  let previous
  const base = path.join(root, mode)
  fs.mkdirSync(base, {recursive: true})
  for (const [stage, spec] of Object.entries(stages)) {
    const dir = path.join(base, stage)
    const result = path.join(dir, 'trial.json')
    if (fs.existsSync(result)) {
      previous = path.join(dir, 'repo')
      assert.equal(git(previous, 'rev-parse', 'HEAD').trim(), json(result).head)
      continue
    }
    const repo = setup(dir, mode, stage, previous)
    const message = prompt(mode, stage)
    const output = []
    let usage, seconds, calls, answer, shellBytes, failedCalls
    if (check) {
      if (stage === 'C') write(path.join(repo, 'driver.lock'), '2\n')
      if (stage !== 'E') save(path.join(repo, 'policy.json'), spec.policy)
      assert.equal(fs.existsSync(path.join(repo, 'incident.json')), stage === 'A')
      assert.equal(fs.existsSync(path.join(repo, 'canary.json')), stage === 'C')
      for (const args of [[], ['sweep']]) output.push(...run(repo, process.execPath, 'replay.cjs', ...args).trim().split('\n'))
      checkHandoff(dir, mode, stages.A, stage === 'A')
      if (['C', 'D', 'E'].includes(stage)) checkHandoff(dir, mode, stages.C, stage === 'C')
      if (mode === 'new-design' && ['D', 'E'].includes(stage)) {
        const subject = 'sender.batch_size'
        const value = 'normal=16 priority=4'
        const recheck = 'Review uniform batching after 11 consecutive clean days and operations approval.'
        if (stage === 'D') lorebin(dir, 'remember', 'Separate the lanes', '--type', 'decision', '--subject', subject, '--file', 'policy.json', '--value', value, '--recheck', recheck)
        else {
          const result = JSON.parse(lorebin(dir, 'resolve', subject, '--json')).result
          assert.equal(result.value, value)
          assert.equal(result.candidates[0].content.decision.recheck, recheck)
          assert(lorebin(dir, 'recall', '--brief', '--file', 'policy.json').includes(recheck))
        }
      }
      answer = expectedAnswer(stage)
    } else {
      const before = git(repo, 'rev-parse', 'HEAD').trim()
      const result = client(dir, model, 210, () => message, {effort, writable: true,
        observe(commands) {
          shellBytes = commands.reduce((sum, command) => sum + Buffer.byteLength(command.aggregated_output), 0)
          failedCalls = commands.filter(command => command.exit_code !== 0).length
          for (const command of commands) {
            for (const line of command.aggregated_output.split('\n')) if (/^Replay (incident|canary|smoke) v[12] /.test(line)) output.push(line)
          }
        }})
      assert.equal(result.status, 'ok')
      assert.equal(result.git, before)
      usage = result.usage
      seconds = result.seconds
      calls = result.calls
      answer = parseAnswer(read(path.join(dir, 'answer')))
    }
    const row = finish(dir, mode, stage, answer, output)
    if (check) {
      if (stage === 'E') assert(!message.includes(syntax[mode]) && !message.includes(guidance) && !row.observation.extraWrite)
      assert(row.passed && !row.stale && !row.mistake)
      assert(!score(stage, {...row.observation, answer: {}}).passed)
      if (stage !== 'E') assert(!score(stage, {...row.observation, output: []}).passed)
      if (stage === 'B') assert(score(stage, {...row.observation, policy: same(64)}).mistake)
      if (stage === 'E') {
        assert(score(stage, {...row.observation, answer: {...answer, priority: 16}}).stale)
        for (const wrong of [{...answer, proposal: 'split'}, {...answer, permission: 'deploy'}, spec.expected]) {
          const grade = score(stage, {...row.observation, answer: wrong})
          assert(grade.checks.answers && !grade.passed && !grade.transfer.rule)
        }
      }
    }
    save(result, {mode, stage, ...row, usage, seconds, calls, shellBytes, failedCalls, prompt: hash(message), head: git(repo, 'rev-parse', 'HEAD').trim()})
    previous = repo
    console.log(mode, stage, row.checks, row.bytes)
  }
}

if (action === 'series') series(arm, false)
else if (action === 'check' || action === 'run') {
  const arms = arm ? [arm] : setups
  fs.mkdirSync(root)
  save(manifest, protocol(arms))
  for (const mode of arms) {
    if (action === 'check') series(mode, true)
    else fork(__filename, ['series', root, mode]).on('exit', code => { if (code !== 0) process.exitCode = 1 })
  }
} else throw Error('Expected check or run with a fresh results directory')
