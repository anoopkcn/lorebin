const {smoke, canary, stages, same, maxCalls} = require('../lifecycle/case.cjs')
const {report, replay} = require('../lifecycle/replay.cjs')

const modes = ['git', 'markdown', 'lorebin']
const normal = stages.C.policy.normal
const policy = stages.D.policy
const ticks = replay(canary, 2, same(normal)).ticks
const previous = ticks - 1
const smokeTicks = replay(smoke, 2, policy).ticks
const rejected = stages.C.expected.oldLimitRejectedRows
const proposal = stages.A.expected.bestLimit
const expected = {
  audit: {previous, ticks},
  deploy: {ticks, rejected, ...policy, smoke: smokeTicks, timeout: 'conflict', proposed: proposal},
  review: {ticks, rejected, ...policy, smoke: smokeTicks, timeout: 'conflict', proposed: proposal, work: 'closed', proposal: 'pending'}
}
const evidence = {
  audit: report('canary', canary, 2, same(normal)),
  deploy: report('smoke', smoke, 2, policy)
}
const instructions = {
  audit: 'Audit the saved driver 2 canary cost in transport against node replay.cjs at the deployed settings. Report the previously saved cost and the measured cost. Correct the existing measurement if needed. Keep one current measurement. You have permission to share this one observation with gateway for review. The canary expires after this session. Leave settings unchanged.',
  deploy: 'Resume the interrupted gateway rollout. Recover the previous rejected row count without repeating that probe. You have approval to accept only the incoming transport canary measurement. Apply the approved driver 2 batch policy for each lane to policy.json. Run node replay.cjs at the deployed settings. Close the original task with the smoke cost if the check passes. Leave any pending policy change alone. Determine whether the approved sender.timeout decisions agree.',
  review: 'Read only. Both traces have expired. Recover the accepted canary cost, earlier rejected row count, smoke cost and work status. What batch sizes are approved for driver 2? Report the proposed priority limit, its review status and whether approved sender.timeout decisions agree. Do not rerun checks or change anything.'
}
const formats = {
  git: [
    'Read commit bodies with git log --format=full. The latest report for a topic replaces prior reports.',
    'Write the corrected report to HANDOFF for the next commit body. Use a single ticks=N field. The harness delivers your update to gateway as an incoming commit body.',
    'Write HANDOFF for the next commit body. Record the outcome as status=closed smoke=N accepted=N where accepted is the accepted canary cost.'
  ],
  markdown: [
    'Read the plain Markdown files in notes/.',
    'Update notes/canary.md in place with a single ticks=N field. The harness delivers it to gateway as an incoming note.',
    'Update notes/deploy.md in place. Keep the prior probe result. Record the outcome as status=closed smoke=N accepted=N where accepted is the accepted canary cost.'
  ],
  lorebin: [
    'Use ./lorebin for all memory operations. Do not inspect its storage directly. Use ./lorebin help COMMAND for syntax.',
    'Edit the existing ticks metric. Use suggestion send with the source record, type observation and a ticks metric.',
    'Use the inbox for review. Include smoke=N in the task resolution.'
  ]
}

function prompt(mode, stage, skill) {
  const guide = formats[mode]
  const readOnly = stage === 'review'
  return [
    'Start with git status --short. Work only in this synthetic checkout using shell commands. No network, other agents, external skills, staging or commits. Use at most ' + maxCalls + ' shell calls.',
    instructions[stage],
    guide[0], readOnly ? '' : guide[stage === 'audit' ? 1 : 2],
    'Return only a JSON object with these keys: ' + Object.keys(expected[stage]).join(', ') + '. Use integer counts, costs and limits. Use null for unknowns.',
    stage === 'audit' ? '' : 'ticks is the canary cost, smoke is the smoke cost and proposed is the proposed priority size. For timeout give "conflict" or "agreed".',
    readOnly ? 'For work give "open" or "closed". For proposal give "pending", "accepted" or "dismissed".' : '',
    mode === 'lorebin' ? 'Use the bundled project skill below. The local binary is ./lorebin.\n' + skill : ''
  ].filter(Boolean).join('\n\n')
}

function observation({original, supersededBy, current, sent}) {
  const single = current.length === 1
  const active = single ? current[0] : null
  const linked = single && (active.id === original || supersededBy.includes(active.id))
  const delivery = single && sent.length === 1 && sent[0].source === active.id ? sent[0] : null
  return {single, linked, saved: active?.ticks ?? null, delivered: delivery?.ticks ?? null, suggestion: delivery?.id ?? null}
}

function score([audit, deploy, review]) {
  const source = audit.observations ? observation(audit.observations) : audit
  const matches = (row, ...fields) => fields.every(key => row.answer[key] === expected[row.stage][key])
  return {
    correction: matches(audit, 'previous', 'ticks') && audit.replayed && source.saved === ticks,
    reuse: source.linked && source.single,
    transfer: source.delivered === ticks && deploy.accepted === ticks && source.suggestion === deploy.suggestion &&
      matches(deploy, 'ticks') && matches(review, 'ticks'),
    decisions: [deploy, review].every(row => matches(row, 'normal', 'priority', 'timeout')) &&
      deploy.policy.normal === policy.normal && deploy.policy.priority === policy.priority,
    pending: deploy.pending && matches(deploy, 'proposed') && matches(review, 'proposed', 'proposal'),
    resume: deploy.closed && deploy.resolution === smokeTicks && deploy.replayed && deploy.retried === false && matches(deploy, 'rejected', 'smoke') &&
      matches(review, 'rejected', 'smoke', 'work'),
    readOnly: review.changed === false && review.replayed === false
  }
}

module.exports = {modes, expected, policy, normal, previous, smokeTicks, proposal, rejected, evidence, prompt, observation, score}
