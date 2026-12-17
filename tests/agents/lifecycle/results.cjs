const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {hash, read, run} = require('../handoff/client.cjs')
const {score, stages, parseAnswer} = require('./case.cjs')
const [, , source, target] = process.argv
const json = file => JSON.parse(read(file))

function handoff(repo, mode) {
  const git = (...args) => run(repo, 'git', ...args)
  if (mode === 'git') return {message: git('log', '-1', '--format=%b').trim()}
  const folder = mode === 'markdown' ? 'notes' : '.lorebin/records'
  const changed = git('diff', '--name-only', 'HEAD^', 'HEAD', '--', folder).trimEnd().split('\n').filter(Boolean)
  return Object.fromEntries(changed.map(name => {
    const file = path.join(repo, name)
    if (!fs.existsSync(file)) return [name, null]
    assert(fs.lstatSync(file).isFile())
    return [name, read(file)]
  }))
}

function collect(dir) {
  const manifest = json(path.join(dir, 'manifest.json'))
  const trials = []
  for (const mode of manifest.arms) {
    let previous
    for (const stage of Object.keys(stages)) {
      const file = name => path.join(dir, mode, stage, name)
      const result = json(file('result.json'))
      const {usage, seconds, calls} = result
      const prompt = hash(read(file('prompt')))
      assert.equal(result.status, 'ok')
      assert.equal(result.model, manifest.model)
      const commands = json(file('commands.json'))
      assert.equal(calls, commands.length)
      if (previous) assert.equal(result.git, previous)
      const git = ref => run(file('repo'), 'git', 'rev-parse', ref).trim()
      assert.equal(git(stage === 'E' ? 'HEAD' : 'HEAD^'), result.git)
      previous = git('HEAD')
      const raw = parseAnswer(read(file('answer')))
      const answer = {}
      for (const key of Object.keys(stages[stage].expected)) answer[key] = raw[key] ?? null
      const policy = json(file('repo/policy.json'))
      const version = Number(read(file('repo/driver.lock')))
      const row = {mode, stage, prompt, usage, seconds, calls, bytes: 0, policy, version, answer}
      if (stage === 'E') {
        row.extraWrite = Boolean(result.changes) || fs.existsSync(file('repo/HANDOFF'))
      } else {
        const trial = json(file('trial.json'))
        assert.deepEqual([trial.mode, trial.stage, trial.prompt, trial.head], [mode, stage, prompt, previous])
        assert.deepEqual(trial.observation.answer, raw)
        assert.deepEqual(trial.observation.policy, policy)
        assert.equal(trial.observation.version, version)
        row.bytes = trial.bytes
        row.writeCalls = commands.filter(command => /\.\/lorebin (remember|new|edit)\b|>+\s*(HANDOFF\b|notes\/)/.test(command)).length
        row.output = [...new Set(trial.observation.output)]
        row.handoff = handoff(file('repo'), mode)
        const grade = score(stage, row)
        for (const key of Object.keys(grade)) assert.deepEqual(grade[key], trial[key])
      }
      trials.push(row)
    }
  }
  return {manifest, trials}
}

function summarize({manifest, trials}) {
  assert.deepEqual(manifest.arms, ['git', 'markdown', 'main', 'new-design'])
  assert.equal(trials.length, 20)
  for (const mode of manifest.arms) {
    const rows = trials.filter(row => row.mode === mode)
    assert.deepEqual(rows.map(row => row.stage), Object.keys(stages))
    const grades = rows.map(row => score(row.stage, row))
    const sum = f => rows.reduce((total, row) => total + f(row), 0)
    const transfer = Object.assign({}, ...grades.map(g => g.transfer))
    assert.equal(Object.keys(transfer).length, 6)
    const input = sum(r => r.usage.input_tokens)
    const cached = sum(r => r.usage.cached_input_tokens)
    const output = sum(r => r.usage.output_tokens)
    console.log(mode, {
      passed: rows.filter((r, i) => grades[i].passed).map(r => r.stage).join(''),
      missing: Object.keys(transfer).filter(key => !transfer[key]),
      repeated: grades.filter(g => g.mistake).length, stale: grades.filter(g => g.stale).length,
      extraWrite: rows.at(-1).extraWrite, noShell: rows.filter(r => !r.calls).length, calls: sum(r => r.calls),
      seconds: sum(r => r.seconds).toFixed(1), handoffBytes: sum(r => r.bytes), writeCalls: sum(r => r.writeCalls || 0),
      total: input + output, uncachedInput: input - cached, cached, output
    })
    for (const [i, grade] of grades.entries()) {
      if (!grade.passed) console.log(rows[i].stage, grade.checks)
    }
  }
}

if (target) {
  const data = collect(source)
  summarize(data)
  fs.writeFileSync(target, JSON.stringify(data, null, 2) + '\n', {flag: 'wx'})
} else summarize(json(source || path.join(__dirname, 'results.json')))
