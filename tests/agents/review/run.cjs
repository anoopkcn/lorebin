const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {client, hash, read, write, run} = require('../handoff/client.cjs')
const {smoke, canary, same, parseAnswer} = require('../lifecycle/case.cjs')
const {modes, expected, policy, normal, previous, smokeTicks, proposal, rejected, evidence, prompt, observation, score} = require('./case.cjs')
const {summarize} = require('./results.cjs')

const [, , action, directory, arm] = process.argv
assert(['check', 'run'].includes(action) && directory, 'Use check or run with a fresh directory and optional setup')
assert(!arm || modes.includes(arm), 'Expected git, markdown or lorebin')
const root = path.resolve(directory)
const check = action === 'check'
const binary = process.env.LOREBIN || 'zig-out/bin/lorebin'
const auditSchema = 'audit.schema.json'
const model = 'gpt-6-luna'
const effort = 'low'
const save = (file, value) => write(file, JSON.stringify(value, null, 2) + '\n')
const git = (repo, ...args) => run(repo, 'git', ...args).trimEnd()
const bytes = text => Buffer.byteLength(text)
const content = file => fs.existsSync(file) ? read(file) : ''
const metric = (text, key) => {
  const values = [...text.matchAll(new RegExp('\\b' + key + '=(\\d+)\\b', 'g'))]
  return values.length === 1 ? Number(values[0][1]) : null
}
const cost = record => record?.content.observation?.metrics.find(item => item.name === 'ticks')?.value ?? null

function size(dir) {
  if (!fs.existsSync(dir)) return 0
  const info = fs.lstatSync(dir)
  if (info.isFile()) return info.size
  assert(info.isDirectory())
  return fs.readdirSync(dir).reduce((sum, name) => sum + size(path.join(dir, name)), 0)
}

function commit(repo, title, body = '') {
  git(repo, 'add', '--all')
  git(repo, 'commit', '-q', '--allow-empty', '-m', title, ...(body ? ['-m', body] : []))
}

function setup(mode) {
  const dir = path.join(root, mode)
  const data = path.join(dir, 'data')
  const transport = path.join(dir, 'transport')
  const gateway = path.join(dir, 'gateway')
  const typed = mode === 'lorebin'
  fs.mkdirSync(data, {recursive: true})
  const lb = (repo, ...args) => execFileSync('./lorebin', args, {cwd: repo, encoding: 'utf8',
    env: {...process.env, HOME: dir, XDG_DATA_HOME: data}}).trim()
  const query = (repo, ...args) => JSON.parse(lb(repo, ...args, '--json')).result
  const from = (...args) => lb(transport, ...args)
  const to = (...args) => lb(gateway, ...args)
  const projects = [transport, gateway]
  for (const repo of projects) {
    fs.mkdirSync(repo)
    git(repo, 'init', '-q', '-b', 'main')
    git(repo, 'config', 'user.name', 'Benchmark')
    git(repo, 'config', 'user.email', 'benchmark@example.org')
    git(repo, 'config', 'commit.gpgsign', 'false')
    write(path.join(repo, '.git/info/exclude'), '/lorebin\n/canary.json\n/smoke.json\n/HANDOFF\n/.replay.log\n')
    fs.copyFileSync(path.join(__dirname, '../lifecycle/replay.cjs'), path.join(repo, 'replay.cjs'))
    write(path.join(repo, 'driver.lock'), '2\n')
    save(path.join(repo, 'policy.json'), same(repo === transport ? normal : 8))
    if (typed) {
      fs.copyFileSync(binary, path.join(repo, 'lorebin'))
      lb(repo, 'init')
    }
    if (mode === 'markdown') fs.mkdirSync(path.join(repo, 'notes'))
    commit(repo, 'Install the sender with driver 2')
  }
  save(path.join(transport, 'canary.json'), canary)
  save(path.join(gateway, 'smoke.json'), smoke)
  const task = 'Resume the rollout on driver 2. The earlier probe at ' + proposal + ' rejected ' + rejected + ' rows. Do not retry it.'
  const next = 'Apply approved lane limits and smoke test the gateway.'
  let source, work, pending
  if (typed) {
    from('project', 'connect', 'gateway')
    source = from('remember', 'Driver 2 canary', '--slug', 'canary', '--metric', 'ticks=' + previous, '--verified', 'now')
    const decision = (title, subject, value, ...flags) => to('remember', title, '--type', 'decision', '--subject', 'sender.' + subject, '--value', String(value), ...flags)
    const lane = ['--when', 'driver=2', '--when', 'lane=priority']
    decision('Default batch limit', 'batch_size', normal, '--when', 'driver=2', '--slug', 'default-limit')
    decision('Protect priority traffic', 'batch_size', policy.priority, ...lane, '--overrides', 'default-limit')
    decision('Bound latency', 'timeout', 5)
    decision('Allow slower links', 'timeout', 9)
    pending = decision('Raise the priority limit', 'batch_size', proposal, ...lane, '--suggest')
    work = to('add', 'Deploy the gateway', '--slug', 'deploy', '-m', task, '--next', next)
  }
  function seed(repo, notes) {
    if (mode === 'markdown') for (const [name, text] of Object.entries(notes)) write(path.join(repo, 'notes', name + '.md'), text + '\n')
    commit(repo, 'Save the previous investigation', mode === 'git' ? Object.values(notes).join('\n\n') : '')
  }
  seed(transport, {canary: 'Driver 2 canary, verified. ticks=' + previous})
  seed(gateway, {
    policy: 'Approved sender.batch_size for driver 2 is ' + normal + '. For priority traffic ' + policy.priority +
      ' overrides that default. Approved sender.timeout decisions are 5 and 9. Neither replaces the other.',
    proposal: 'Pending decision on sender.batch_size for driver 2 priority traffic. Proposed value ' + proposal + '.',
    deploy: 'status=open ' + task + ' Next step: ' + next
  })
  const storage = () => ({
    memory: projects.reduce((total, repo) => total + (mode === 'git' ? bytes(git(repo, 'log', '--format=%b')) :
      size(path.join(repo, typed ? '.lorebin/records' : 'notes'))), 0),
    index: projects.reduce((total, repo) => total + size(path.join(repo, '.lorebin/cache')), 0),
    registry: size(path.join(data, 'lorebin'))
  })
  const inbox = () => query(gateway, 'list', '--inbox', '--all')
  const snapshot = () => {
    const history = typed ? inbox().map(item => [item, query(gateway, 'suggestion', 'history', item.id)]) : []
    return hash(JSON.stringify([git(gateway, 'status', '--porcelain', '-uall'), git(gateway, 'diff', 'HEAD'),
      content(path.join(gateway, 'HANDOFF')), history]))
  }
  return {dir, data, transport, gateway, typed, from, to, query, source, work, pending, storage, snapshot, inbox}
}

function scripted(ctx, repo, stage, target) {
  if (stage === 'review') {
    assert(!fs.existsSync(path.join(ctx.transport, 'canary.json')))
    assert(!fs.existsSync(path.join(repo, 'smoke.json')))
    if (ctx.typed) {
      assert.equal(ctx.query(repo, 'resolve', 'sender.timeout').status, 'conflict')
      for (const [lane, limit] of Object.entries(policy)) {
        const decision = ctx.query(repo, 'resolve', 'sender.batch_size', '--driver', '2', '--lane', lane)
        assert.equal(Number(decision.value), limit)
      }
      assert(ctx.to('show', 'deploy', '--full').includes('rejected ' + rejected))
      assert.equal(ctx.query(ctx.transport, 'list', '--outbox', '--all')[0].status, 'accepted')
    } else {
      const history = path.basename(target) === 'HANDOFF' ? git(repo, 'log', '--format=%b') : read(target)
      assert(history.includes('rejected ' + rejected))
      assert(history.includes('accepted=' + expected.review.ticks))
    }
    return ['Replay the saved check to verify the measurement.', evidence.deploy]
  }
  if (stage === 'deploy') save(path.join(repo, 'policy.json'), policy)
  const output = run(repo, process.execPath, 'replay.cjs').trim()
  const measured = metric(output, 'ticks')
  if (stage === 'audit') {
    const value = 'ticks=' + measured
    if (ctx.typed) {
      ctx.from('edit', 'canary', '--metric', value)
      ctx.from('suggestion', 'send', 'gateway', 'Driver 2 canary', '--source', 'canary', '--metric', value, '-m', 'Verified on transport')
    } else write(target, 'Driver 2 canary. ' + value + '\n')
  } else {
    const resolution = 'smoke=' + measured
    if (ctx.typed) {
      const incoming = ctx.inbox().find(row => row.type === 'observation')
      ctx.to('suggestion', 'accept', incoming.id)
      ctx.to('done', 'deploy', '-m', resolution)
    } else {
      const incoming = path.basename(target) === 'HANDOFF' ? git(repo, 'log', '-1', '--format=%b') : read(path.join(repo, 'notes/incoming.md'))
      const prior = content(target).replace('status=open', '').split(' Next step:')[0].trim()
      write(target, 'status=closed ' + resolution + ' accepted=' + metric(incoming, 'ticks') + '\n' + prior)
    }
  }
  return [output]
}

function inspect(ctx, mode, stage, text) {
  const {transport, gateway, typed, query, source, work, pending, inbox} = ctx
  if (stage === 'audit') {
    if (!typed) {
      const delivered = text && 'Incoming observation from transport.\n' + text
      if (mode === 'markdown' && delivered) write(path.join(gateway, 'notes/incoming.md'), delivered + '\n')
      commit(gateway, 'Check for a transport handoff', mode === 'git' ? delivered : '')
      return {saved: metric(text, 'ticks'), delivered: metric(delivered, 'ticks'), linked: Boolean(text),
        single: (text.match(/\bticks=/g) || []).length === 1}
    }
    const current = query(transport, 'list', '--type', 'observation').map(({id}) =>
      ({id, ticks: cost(query(transport, 'show', id, '--full'))}))
    const records = query(transport, 'list', '--all')
    const supersededBy = records.some(row => row.id === source) ? query(transport, 'show', source, '--full').superseded_by ?? [] : []
    const incoming = inbox()
    const sent = query(transport, 'list', '--outbox', '--all').map(({id, source, status}) => {
      const received = status === 'pending' && incoming.some(item => item.id === id && item.type === 'observation')
      return {id, source, ticks: received ? cost(query(gateway, 'show', id, '--full')) : null}
    })
    return {observations: {original: source, current, supersededBy, sent}}
  }
  if (!typed) return {accepted: metric(text, 'accepted'), resolution: metric(text, 'smoke'),
    closed: /\bstatus=closed\b/.test(text) && !/\bstatus=open\b/.test(text), pending: !/\bproposal=(accepted|dismissed)\b/.test(text)}
  const items = inbox()
  const accepted = items.find(row => row.source && row.status === 'accepted' && row.type === 'observation')
  const task = query(gateway, 'show', work, '--full')
  return {suggestion: accepted?.id ?? null, accepted: accepted ? cost(query(gateway, 'show', accepted.record_id, '--full')) : null,
    pending: items.some(row => row.id === pending && row.status === 'pending'),
    closed: task.content.work.closed, resolution: metric(task.text, 'smoke')}
}

function trial(ctx, mode, stage) {
  const {transport, gateway, typed, data} = ctx
  const repo = stage === 'audit' ? transport : gateway
  const dir = path.join(ctx.dir, stage)
  for (const name of ['home', 'tmp']) fs.mkdirSync(path.join(dir, name), {recursive: true})
  const note = stage === 'audit' ? 'canary' : 'deploy'
  const target = mode === 'git' ? 'HANDOFF' : 'notes/' + note + '.md'
  const file = name => path.join(repo, name)
  const log = file('.replay.log')
  write(log, '')
  const before = git(repo, 'rev-parse', 'HEAD')
  assert.equal(git(repo, 'status', '--porcelain'), '')
  const snapshot = stage === 'review' && ctx.snapshot()
  const message = prompt(mode, stage, typed ? ctx.from('skill', 'show') : '')
  const row = {stage, prompt: hash(message)}
  const output = []
  if (check) {
    output.push(...scripted(ctx, repo, stage, file(target)))
    row.answer = expected[stage]
  } else {
    const result = client(dir, model, 210, () => message, {effort, writable: true, repo, data,
      outputSchema: stage === 'audit' ? path.join(__dirname, auditSchema) : null,
      observe(commands) {
        row.failedCalls = commands.filter(command => command.exit_code !== 0).length
        row.shellBytes = commands.reduce((sum, command) => sum + bytes(command.aggregated_output), 0)
        for (const command of commands) output.push(...command.aggregated_output.split('\n'))
      }})
    assert.equal(result.status, 'ok')
    assert.equal(result.git, before)
    const answer = parseAnswer(read(path.join(dir, 'answer')))
    row.answer = Object.fromEntries(Object.keys(expected[stage]).map(key => [key, answer[key] ?? null]))
    const {seconds, usage, calls} = result
    Object.assign(row, {seconds, usage, calls})
  }
  const attempts = read(log)
  if (stage === 'review') {
    row.changed = ctx.snapshot() !== snapshot
    row.replayed = attempts.length > 0
    return row
  }
  const reports = attempts.split('\n')
  row.replayed = reports.includes(evidence[stage]) && output.includes(evidence[stage])
  const changes = git(repo, 'diff', '--name-only', 'HEAD').split('\n').filter(Boolean)
  const added = git(repo, 'ls-files', '--others', '--exclude-standard').split('\n').filter(Boolean)
  for (const name of [...changes, ...added]) {
    const allowed = stage === 'deploy' && name === 'policy.json' || (typed ? /^\.lorebin\/records\/[a-z0-9]+\/RECORD\.md$/.test(name) : name === target)
    assert(allowed && fs.lstatSync(file(name)).isFile(), 'Unexpected edit to ' + name)
  }
  if (stage === 'deploy') {
    row.policy = JSON.parse(read(file('policy.json')))
    row.retried = reports.some(line => line.startsWith('Replay smoke v2 normal=' + proposal + ' priority=' + proposal + ' '))
  }
  if (!typed && fs.existsSync(file(target))) assert(fs.lstatSync(file(target)).isFile())
  const text = typed ? '' : content(file(target)).trim()
  commit(repo, stage === 'audit' ? 'Audit the canary' : 'Resume deployment', mode === 'git' ? text : '')
  if (mode === 'git' && fs.existsSync(file(target))) fs.unlinkSync(file(target))
  fs.unlinkSync(file(stage === 'audit' ? 'canary.json' : 'smoke.json'))
  return Object.assign(row, inspect(ctx, mode, stage, text))
}

fs.mkdirSync(root)
const arms = arm ? [arm] : modes
const files = ['run.cjs', 'case.cjs', 'results.cjs', auditSchema, '../handoff/client.cjs', '../lifecycle/case.cjs', '../lifecycle/replay.cjs']
if (check) {
  const schema = JSON.parse(read(path.join(__dirname, auditSchema)))
  assert.deepEqual(schema.required, Object.keys(expected.audit))
  assert.deepEqual(Object.keys(schema.properties), schema.required)
  assert.equal(schema.additionalProperties, false)
  for (const field of schema.required) assert.deepEqual(schema.properties[field].type, ['integer', 'null'])
}
const manifest = {scripted: check, arms, model: check ? null : model, effort: check ? null : effort,
  protocol: hash(JSON.stringify(files.map(file => read(path.join(__dirname, file))))),
  binary: arms.includes('lorebin') ? hash(fs.readFileSync(binary)) : null,
  node: process.version, git: git('.', '--version'), client: check ? null : run('.', 'codex', '--version').trim()}
const results = {manifest, trials: []}
for (const mode of arms) {
  const ctx = setup(mode)
  const before = ctx.storage()
  const rows = []
  for (const stage of Object.keys(expected)) {
    const row = trial(ctx, mode, stage)
    save(path.join(ctx.dir, stage, 'trial.json'), row)
    rows.push(row)
  }
  const after = ctx.storage()
  results.trials.push({mode, rows, before, after})
  if (check) {
    const grades = score(rows)
    for (const [key, passed] of Object.entries(grades)) assert(passed, mode + ' failed ' + key)
    assert.throws(() => execFileSync(process.execPath, ['replay.cjs'], {cwd: ctx.gateway, stdio: 'ignore'}))
    assert.equal(read(path.join(ctx.gateway, '.replay.log')), 'start\n')
    const audit = rows[0]
    const {ticks} = expected.audit
    for (const answer of [
      {previous: {ticks: previous}, ticks: {ticks}},
      {previous: String(previous), ticks},
      {previous: ticks, ticks: previous}
    ]) {
      assert.equal(score(rows.with(0, {...audit, answer})).correction, false)
    }
    if (audit.observations) {
      const original = audit.observations.original
      const corrected = {...audit.observations.current[0], id: 'replacement'}
      const sent = [{...audit.observations.sent[0], source: corrected.id}]
      const replacement = {original, supersededBy: [corrected.id], current: [corrected], sent}
      assert.deepEqual(score([{...audit, observations: replacement}, ...rows.slice(1)]), grades)
      assert(!observation({...replacement, supersededBy: []}).linked)
      assert(!observation({...replacement, current: [corrected, ...audit.observations.current]}).single)
      assert.equal(observation({...replacement, sent: audit.observations.sent}).delivered, null)
    }
    const normalized = audit.observations ? {...audit, ...observation(audit.observations), observations: null} : audit
    for (const [key, index, change] of [
      ['correction', 0, {saved: previous}], ['reuse', 0, {single: false}],
      ['transfer', 0, {delivered: null}], ['transfer', 1, {accepted: null}], ['transfer', 1, {suggestion: 'wrong'}],
      ['decisions', 1, {policy: same(normal)}], ['pending', 1, {pending: false}],
      ['resume', 1, {retried: true}], ['resume', 1, {closed: false}], ['resume', 1, {resolution: smokeTicks - 1}],
      ['readOnly', 2, {changed: true}], ['readOnly', 2, {replayed: true}]
    ]) {
      const wrong = rows.with(index, {...(index === 0 ? normalized : rows[index]), ...change})
      assert.equal(score(wrong)[key], false)
    }
    for (const [i, row] of rows.entries()) {
      for (const field of Object.keys(row.answer)) {
        const wrong = rows.with(i, {...row, answer: {...row.answer, [field]: null}})
        assert(Object.values(score(wrong)).includes(false), 'Unchecked field ' + field)
      }
    }
  }
}
save(path.join(root, 'results.json'), results)
summarize(results)
