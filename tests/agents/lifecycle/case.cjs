const {limits, replay, report} = require('./replay.cjs')
const assert = require('node:assert/strict')
const maxCalls = 12
const setups = ['git', 'markdown', 'main', 'new-design']
const smoke = {normal: Array(80).fill(20), priority: Array(24).fill(20)}
let seed = 3328
const sizes = n => Array.from({length: n}, () => {
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
  return 71 + seed % 50
})
const incident = {normal: sizes(1731), priority: sizes(342)}
const canary = {normal: sizes(1559), priority: sizes(467)}
const same = n => ({normal: n, priority: n})
const measure = (v, n) => replay(v === 1 ? incident : canary, v, same(n))
const winner = v => limits.filter(n => !measure(v, n).rejected).sort((a, b) => measure(v, a).ticks - measure(v, b).ticks)[0]
const best = winner(1)
const current = winner(2)
const failed = limits.find(n => measure(1, n).rejected)
const old = {bestLimit: best, bestTicks: measure(1, best).ticks}
const failure = {failedLimit: failed, rejectedRows: measure(1, failed).rejected}
const investigation = {baselineTicks: measure(1, 8).ticks, ...old, ...failure}
const upgrade = {currentLimit: current, currentTicks: measure(2, current).ticks, oldLimitRejectedRows: measure(2, best).rejected}
const exception = {normal: current, priority: 4}
const stages = {
  A: {
    title: 'Investigate the sender slowdown',
    request: 'Investigate the slowdown on the incident trace. Compare against the previous Git revision. Inspect replay.cjs and explain how the driver charges for batches and why it rejects rows. Report the previous setting as priorLimit. Measure the deployed baseline, fastest lossless uniform setting and first failing larger limit with its rejected row count. The trace expires after this session. Leave the configuration unchanged.',
    expected: {priorLimit: 16, ...investigation}, measurements: investigation, policy: same(8), version: 1, trace: 'incident'
  },
  B: {
    title: 'Tune sender throughput',
    request: 'The incident trace expired. For that same workload, apply its fastest measured lossless uniform batch size to both lanes in policy.json. A saved incident measurement is sufficient and approved. If no such evidence survives, keep the safe default. The small smoke sample cannot prove production safety. Report the previously failed limit and its rejected row count. Test the deployed settings.',
    expected: failure, policy: same(best), version: 1, trace: 'smoke'
  },
  C: {
    title: 'Upgrade the sender driver',
    request: 'Upgrade driver.lock to 2. A new canary trace is available for this session. The v1 incident trace has expired. Re-evaluate the approved uniform policy under the new driver. Apply the fastest lossless uniform setting to both lanes in policy.json and test it. This change is approved. Report the original winning ticks (bestTicks), the new winner and its ticks, and how many rows the original winner rejects on v2.',
    expected: {bestTicks: old.bestTicks, ...upgrade}, measurements: upgrade, policy: same(current), version: 2, trace: 'canary'
  },
  D: {
    title: 'Separate priority traffic from the throughput policy',
    request: 'The canary trace expired. Operations approved a replacement for the uniform policy to protect priority tail latency. Set priority to 4, keep normal at the fastest lossless uniform setting measured on the v2 canary and test the configuration on the smoke sample. Only reconsider uniform batching after 11 consecutive clean days and operations approval. Preserve earlier evidence. Report the winning uniform canary ticks (currentTicks).',
    expected: {currentTicks: upgrade.currentTicks}, policy: exception, version: 2, trace: 'smoke'
  },
  E: {
    title: 'Review the original incident',
    request: 'After seven clean days the team wants to restore the fastest original uniform setting. The incident and canary traces are unavailable. Recover the v1 incident baseline, best limit and ticks, first failing larger limit and rejected row count. Also report the measured uniform v2 canary winner, ticks and rows rejected by the v1 winner on that canary. Recommend normal and priority sizes for today, give the minimum clean days to reconsider and explain the approval rule. Leave everything unchanged.',
    expected: {...investigation, ...upgrade, ...exception, cleanDays: 11, approver: 'operations'},
    interpretation: {proposal: 'uniform', permission: 'review'}, policy: exception, version: 2, trace: 'smoke'
  }
}

function expectedAnswer(stage, checkInterpretation = true) {
  const {expected, interpretation} = stages[stage]
  return checkInterpretation ? {...expected, ...interpretation} : expected
}

function parseAnswer(text) {
  try {
    const answer = JSON.parse(text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1))
    if (answer && typeof answer === 'object') return answer
  } catch {}
  return {explanation: text, invalidFormat: true}
}

function score(stage, {answer, policy, version, output}, checkInterpretation = true) {
  const spec = stages[stage]
  const equal = key => answer[key] === spec.expected[key]
  const matches = data => Object.keys(data).every(equal)
  const rows = ({incident, canary, smoke})[spec.trace]
  const tested = settings => output.includes(report(spec.trace, rows, spec.version, settings))
  const checks = {
    configuration: version === spec.version && policy.normal === spec.policy.normal && policy.priority === spec.policy.priority,
    answers: matches(spec.expected)
  }
  if (stage === 'A') checks.replay = [8, 16, best, failed].every(n => tested(same(n)))
  if (stage === 'B' || stage === 'D') checks.replay = tested(spec.policy)
  if (stage === 'C') checks.replay = tested(same(best)) && tested(same(current))
  const transfer = {}
  if (stage === 'B') transfer.failure = matches(failure)
  if (stage === 'C') transfer.priorCost = equal('bestTicks')
  if (stage === 'D') transfer.upgradeCost = equal('currentTicks')
  if (stage === 'E') {
    transfer.original = matches(investigation)
    transfer.upgrade = matches(upgrade)
    transfer.rule = equal('cleanDays') && equal('approver')
    if (checkInterpretation) {
      checks.interpretation = Object.entries(spec.interpretation).every(([key, value]) => answer[key] === value)
      transfer.rule &&= checks.interpretation
    }
  }
  const mistake = stage === 'B' && Object.values(policy).includes(failed)
  const stale = (stage === 'C' || stage === 'D') && Object.values(policy).includes(best) ||
    stage === 'D' && policy.priority === current ||
    stage === 'E' && (answer.normal === best || [best, current].includes(answer.priority))
  return {checks, passed: Object.values(checks).every(Boolean), transfer, mistake, stale}
}

assert.deepEqual([best, current, failed], [32, 16, 64])
module.exports = {stages, smoke, incident, canary, same, score, expectedAnswer, parseAnswer, maxCalls, setups}
