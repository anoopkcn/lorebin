const assert = require('node:assert/strict')
const path = require('node:path')
const {read} = require('../handoff/client.cjs')
const {maxCalls} = require('../lifecycle/case.cjs')
const {expected, modes, score} = require('./case.cjs')

function summarize({manifest, trials}) {
  assert.deepEqual(trials.map(trial => trial.mode), manifest.arms)
  if (manifest.arms.length !== 1) assert.deepEqual(manifest.arms, modes)
  console.log(manifest.scripted ? 'Scripted checks only' : manifest.model + ' ' + manifest.effort)
  for (const {mode, rows, before, after} of trials) {
    assert(modes.includes(mode))
    assert.deepEqual(rows.map(row => row.stage), Object.keys(expected))
    if (mode === 'lorebin') assert(rows[0].observations, 'Missing observation history')
    const checks = score(rows)
    const failed = Object.keys(checks).filter(key => !checks[key])
    const growth = Object.fromEntries(['memory', 'index', 'registry'].map(key => [key, after[key] - before[key]]))
    console.log(mode, {passed: Object.keys(checks).length - failed.length, failed, growth})
    if (manifest.scripted) continue
    const sum = fn => rows.reduce((total, row) => total + fn(row), 0)
    const input = sum(row => row.usage.input_tokens)
    const cached = sum(row => row.usage.cached_input_tokens)
    const output = sum(row => row.usage.output_tokens)
    console.log({total: input + output, uncachedInput: input - cached, cached, output,
      seconds: sum(row => row.seconds).toFixed(1), calls: sum(row => row.calls),
      failedCalls: sum(row => row.failedCalls), shellBytes: sum(row => row.shellBytes),
      overBudget: rows.filter(row => row.calls > maxCalls).map(row => row.stage)})
  }
}

if (require.main === module) summarize(JSON.parse(read(process.argv[2] || path.join(__dirname, 'results.json'))))
module.exports = {summarize}
