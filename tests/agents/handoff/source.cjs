const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const {read, write, hash, models, scope, definitions, checkout, client} = require('./client.cjs')
const {simulate} = require('./workload.cjs')

const [, , action, target] = process.argv
const root = path.resolve(target)
const dir = path.join(root, action)
const snapshot = path.join(root, 'export')

if (action === 'prepare') {
  fs.mkdirSync(root)
  simulate(snapshot)
  checkout(path.join(root, 'investigate'), snapshot)
  checkout(path.join(root, 'record'))
} else if (action === 'investigate') {
  client(dir, models[0], 360, () => [scope, definitions,
    'Investigate the synthetic upload incident using the two unordered logs in export/ and the worker code. Compute exact measurements. Distinguish client outcomes from service writes. Include the following in a concise factual report with sources, caveats and follow-up checks.',
    'Audit (1) retry yield including total uploads, total attempts, success counts by attempt, final failures and effects of a two-attempt cap, (2) receipt redelivery count, number of uploads with several distinct commits, excess commits and failed uploads with a commit, (3) nearest-rank p95s of final-attempt duration and total elapsed per upload, including failures, and count above 1200 ms end to end, (4) final failures and denominators by lane, overall and within each region, with a rollout recommendation.',
    'Check your numbers against the data. Do not write handoff notes yet.'].join('\n\n'))
  for (const f of fs.readdirSync(snapshot)) assert.equal(hash(read(path.join(snapshot, f))), hash(read(path.join(dir, 'repo/export', f))))
} else if (action === 'record') {
  const input = read(path.join(root, 'investigate/answer'))
  const result = client(dir, models[0], 180, () => [
    'Turn the analysis below into four stand-alone engineering handoff notes about this upload incident. Use only this analysis. Do not use any tools. Preserve exact measurements, comparisons, caveats and the next check for each topic. Include the data source. Use ASCII, complete sentences, no semicolons and no introductory colons. Keep each body under 150 words.',
    'Return only a JSON array with four objects having title and body string fields. Use one paragraph per body without Markdown headings. Order them as retry yield, duplicate writes, latency, canary rollout.', input
  ].join('\n\n'))
  assert.equal(result.calls, 0)
  const notes = JSON.parse(read(path.join(dir, 'answer')).trim().replace(/^```json\s*|\s*```$/g, ''))
  assert.equal(notes.length, 4)
  write(path.join(root, 'findings.json'), JSON.stringify(notes, null, 2))
} else throw new Error('Use prepare DIR, investigate DIR or record DIR')
