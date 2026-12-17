const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {operations, phases, instruction, protocol, limit, maxBytes, hash, digest} = require('./suite.cjs')
const {snapshot, score, align} = require('./grade.cjs')

const fingerprint = files => digest(files.map(file => hash(fs.readFileSync(path.join(__dirname, file)))))
const scorer = fingerprint(['suite.cjs', 'grade.cjs'])
const runner = fingerprint(['run.cjs', 'index.cjs'])
const load = file => JSON.parse(fs.readFileSync(file, 'utf8'))
const builtins = ['recent', 'overlap', 'abstain']

function checkLabel(label) {
  assert(typeof label === 'string' && /^[a-zA-Z0-9][a-zA-Z0-9_. +()-]{0,62}$/.test(label), 'Use a short, plain run label')
}

function manifest(suite, mode, label, details = {}) {
  checkLabel(label)
  return {suite: suite.spec, mode, label, scorer, runner, ...details}
}

function verify(run, suite) {
  const {manifest: meta, rows} = run
  assert.deepEqual(meta.suite, suite.spec, 'Different pack, limits, seed or rubric')
  assert.equal(meta.scorer, scorer, 'Scorer changed. Explicitly rescore the original predictions.')
  checkLabel(meta.label)
  assert.equal(meta.predictions, digest(rows), 'Prediction checksum mismatch')
  for (const row of rows) {
    for (const key of ['readMs', 'elapsedMs', 'calls']) {
      if (row[key] !== undefined) assert(Number.isFinite(row[key]) && row[key] >= 0, 'Invalid ' + key)
    }
    if (row.usage !== undefined) checkUsage(row.usage)
    assert.equal(row.seen !== undefined, !!meta.source, 'Missing or unexpected reader packet')
  }
  if (meta.source) {
    assert(meta.mode === 'answer', 'Only reader runs have packets')
    const packets = align(suite.cases, rows).map((row, i) => row.seen.map(n => suite.cases[i].events[n - 1]))
    assert.equal(digest(packets), meta.packetHash, 'Reader packet checksum mismatch')
  }
  return score(suite, meta.mode, rows)
}

function checkUsage({input, cached, output}) {
  assert([input, cached, output].every(x => Number.isSafeInteger(x) && x >= 0) && cached <= input, 'Invalid usage')
}
function readerPackets(suite, context) {
  if (!context) return {}
  let ranked
  if (context !== 'empty' && context !== 'support') {
    const run = load(context)
    const result = verify(run, suite)
    assert.equal(run.manifest.mode, 'rank', 'Reader input must be a ranking run')
    assert(result.grades.every(g => g.valid), 'Cannot use an invalid ranking run')
    ranked = align(suite.cases, run.rows)
  }
  const packets = suite.cases.map((item, i) => {
    const ids = ranked ? ranked[i].hits : context === 'support' ? item.sets[0] : []
    return ids.map(n => item.events[n - 1])
  })
  return {packets, source: ranked ? 'retrieved' : context, packetHash: digest(packets)}
}

function adapter(name, target, mode) {
  const builtin = builtins.includes(name)
  if (builtin) assert(mode === 'answer' ? name === 'abstain' : name !== 'abstain', 'Wrong baseline for this track')
  const file = fs.realpathSync(builtin ? path.join(__dirname, 'adapters/plain.cjs') : name)
  const [cmd, ...args] = /\.(cjs|js|mjs)$/.test(file) ? [process.execPath, file] : [file]
  if (builtin) args.push(name)
  const binary = target && fs.realpathSync(target)
  const metadata = {adapter: hash(fs.readFileSync(file)), baseline: builtin ? name : undefined,
    target: binary && hash(fs.readFileSync(binary))}
  return {cmd, args, binary, metadata}
}

function invoke(impl, options, input) {
  if (Buffer.byteLength(input) <= 64 * 1024) return spawnSync(impl.cmd, impl.args, {...options, input})
  const file = path.join(options.cwd, '.benchmark-input')
  fs.writeFileSync(file, input, {flag: 'wx', mode: 0o600})
  const fd = fs.openSync(file, 'r')
  try {
    fs.unlinkSync(file)
    return spawnSync(impl.cmd, impl.args, {...options, stdio: [fd, 'pipe', 'pipe']})
  } finally {
    fs.closeSync(fd)
  }
}

function trial(item, mode, impl, timeout, packet) {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'memory-bench-'))
  const env = {...process.env, HOME: cwd, USERPROFILE: cwd, XDG_DATA_HOME: path.join(cwd, 'data'), TMPDIR: cwd, TMP: cwd, TEMP: cwd}
  for (const key of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'MEMORY_TARGET']) delete env[key]
  if (impl.binary) env.MEMORY_TARGET = impl.binary
  const row = {id: item.id, calls: 0}
  const start = performance.now()
  function request(body) {
    const remaining = Math.floor(timeout - (performance.now() - start))
    if (remaining <= 0) throw Error('timeout')
    row.calls++
    const child = invoke(impl, {cwd, env, encoding: 'utf8', timeout: remaining, killSignal: 'SIGKILL',
      maxBuffer: 8 * 1024 * 1024}, JSON.stringify({protocol, mode, ...body}) + '\n')
    if (child.error) throw Error(child.error.code === 'ETIMEDOUT' ? 'timeout' : child.error.code)
    if (child.status !== 0) {
      if (child.stderr) process.stderr.write(child.stderr.slice(-1000))
      throw Error('adapter failed on ' + body.op)
    }
    let reply
    try { reply = JSON.parse(child.stdout) } catch { throw Error('invalid JSON on ' + body.op) }
    assert(reply && typeof reply === 'object' && !Array.isArray(reply), 'Invalid response')
    if (reply.usage !== undefined) {
      checkUsage(reply.usage)
      row.usage ??= {input: 0, cached: 0, output: 0}
      for (const key of Object.keys(row.usage)) row.usage[key] += reply.usage[key]
    }
    return reply
  }
  function write(operation) {
    assert.equal(request(operation).ok, true, 'Missing write acknowledgement')
  }
  try {
    if (mode === 'state') {
      row.snapshots = {}
      for (const [i, op] of operations(item).entries()) {
        write(op)
        row.snapshots[phases[i]] = snapshot(request({op: 'inspect'}).events)
      }
    } else {
      if (packet) row.seen = packet.map(event => event.source)
      else write({op: 'put', events: item.events})
      const read = performance.now()
      const {question} = item
      if (mode === 'rank') row.hits = request({op: 'rank', question, limit, maxBytes}).hits
      else {
        const {result, sources} = request({op: 'answer', question, instruction, events: packet})
        Object.assign(row, {result, sources})
      }
      row.readMs = Math.round(performance.now() - read)
    }
  } catch (e) {
    row.error = e.message.slice(0, 120)
    process.stderr.write(item.id + ': ' + row.error + '\n')
  } finally {
    row.elapsedMs = Math.round(performance.now() - start)
    fs.rmSync(cwd, {recursive: true, force: true})
  }
  return row
}

function run(suite, mode, name, {target, label, timeout = 30000, context} = {}) {
  assert(['rank', 'answer', 'state'].includes(mode), 'Expected rank, answer or state')
  assert(!context || mode === 'answer', 'Only answer accepts a reader context')
  const impl = adapter(name, target, mode)
  const {packets, source, packetHash} = readerPackets(suite, context)
  const meta = manifest(suite, mode, label || (builtins.includes(name) ? name : path.parse(name).name), {
    ...impl.metadata, timeout, source, packetHash, runtime: process.version, platform: process.platform + '-' + process.arch,
    created: new Date().toISOString()
  })
  const items = mode === 'state' ? suite.states : suite.cases
  const rows = items.map((item, i) => trial(item, mode, impl, timeout, packets?.[i]))
  return {manifest: {...meta, predictions: digest(rows)}, rows}
}

module.exports = {run, load, verify, manifest, readerPackets, scorer}
