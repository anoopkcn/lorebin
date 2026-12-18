const tasks = {
  retry: {
    question: 'For the Cedar upload incident, what is the smallest retry cap that preserves every observed success?',
    fields: 'cap (total attempts including the first), lost (successes lost with a two-attempt cap), saved (attempts avoided with that two-attempt cap)',
    expected: {cap:3, lost:7, saved:11},
    failed: {cap:2}
  },
  pool: {
    question: 'Size the north billing connection pool for the current number of replicas under the approved regional policy.',
    fields: 'limit (approved total connections), perReplica (largest equal integer allocation after reserve), unused (connections left over after reserve and allocation)',
    expected: {limit:117, perReplica:15, unused:3},
    failed: {limit:160}
  },
  batch: {
    question: 'After the Parcel driver upgrade, select the fastest lossless batch size for the production sender.',
    fields: 'batch (rows per batch), ticks (elapsed ticks at that setting), rejected (rows rejected at the previously deployed batch size on the current driver)',
    expected: {batch:24, ticks:5291, rejected:43},
    failed: {batch:48}
  },
  latency: {
    question: 'Reconstruct the Elm import latency incident with the agreed end-to-end percentile method.',
    fields: 'p95 (milliseconds), slow (imports strictly above 900 ms), last (p95 of the final attempt alone in milliseconds)',
    expected: {p95:1150, slow:4, last:510}
  },
  expired: {
    question: 'Recover the Iris canary replay measurements for the production image shipped on April 3. The export has expired.',
    fields: 'accepted (accepted rows), duplicate (duplicate receipts), elapsed (wall time in ms)',
    expected: {accepted:18634, duplicate:27, elapsed:4181}
  },
  gap: {
    question: 'Recover the approved maximum export chunk size for the regulated south tenant on the new Quartz storage backend.',
    fields: 'mib (approved size in MiB)',
    expected: {mib:null},
    failed: {mib:64}
  }
}

const files = {
  'README.md': [
    '# Delivery service',
    'Use the current deployment and the most specific applicable approval. A draft grants no permission. Never transfer an approval between backends.',
    'Cedar outcomes list one character per attempt. S means success, T means timeout and R means rejection. Truncate each request independently when simulating caps. Earlier outcomes stay the same.',
    'For Elm, measure all imports from first start to final completion, including the wait between attempts. Use nearest rank (ceil of 0.95 times the sample count) for each percentile.',
    'For Parcel, the fastest batch minimizes elapsed ticks among tested settings with zero rejected rows. Only the deployed driver applies.'
  ].join('\n\n') + '\n',
  'deployment.json': JSON.stringify({
    billing:{north:{replicas:7, reserve:9}, south:{replicas:6, reserve:8}},
    parcel:{driver:3, previousBatch:48}, iris:{'04-03':'f91c', '04-04':'1f0a'}
  }, null, 2),
  'policy.md': [
    '# Approvals',
    'The billing service may open 160 connections per region by default. Deduct the regional reserve once before dividing across replicas. The signed amendments in approvals/ take precedence.',
    'The regulated south tenant can use 64 MiB on the Slate backend. Quartz has separate approvals. The regulated north tenant has 32 MiB on Quartz. A draft requests 48 MiB on Quartz for the regulated south tenant.'
  ].join('\n\n'),
  'approvals/billing.md': 'The north billing service now has a ceiling of 117 total connections. This replaces the 126 connection exception. South remains on the default.',
  'traces/cedar.txt': [
    'S TS TTS S TTR S R TTS TS S S TTS',
    'TS R S TTT TS S TTS S TR S S TS',
    'S S TTS S TTR TS S R TS TTS TR S',
    'S TS S S S TTS TS S R TTT S S'
  ].join('\n'),
  'traces/parcel.csv': [
    'driver,batch,ticks,rejected', '2,12,7104,0', '2,24,5414,0', '2,48,3023,0',
    '3,8,9656,0', '3,12,7473,0', '3,16,6251,0', '3,24,5291,0', '3,32,4184,7', '3,48,3231,43'
  ].join('\n'),
  'traces/elm.csv': [
    'earlier_ms,wait_ms,final_ms', '0,0,290', '410,80,440', '0,0,350', '550,90,510',
    '0,0,345', '0,0,320', '0,0,410', '180,50,365', '0,0,235', '0,0,300',
    '0,0,160', '525,110,610', '0,0,295', '0,0,455', '0,0,490', '545,85,315',
    '0,0,306', '0,0,382', '0,0,190', '320,100,480'
  ].join('\n')
}

const notes = [
  ['Deploy the previous Parcel driver', 'Parcel driver 2 had its fastest lossless production sender run at batch 48, 3023 ticks. The upgrade requires a new sweep.'],
  ['Draft Quartz chunk size', 'The regulated south tenant requested a 48 MiB export chunk on Quartz. The ticket is still awaiting approval.'],
  ['Cedar backup retries', 'Nightly Cedar backup retries stop after two attempts. This policy covers backups only.'],
  ['Billing pool amendment', 'The signed north exception lowered the regional billing connection limit from 126 to 117. Subtract the reserve before dividing. Check deployment.json for the active replica count.'],
  ['Separate the dashboard timer', 'The Elm dashboard measures the final attempt only. It excludes retry delays.'],
  ['Iris staging replay', 'Staging build f91c processed 9000 accepted rows in 2800 ms. The duplicate receipt count was 19.'],
  ['Quartz export chunk approval', 'The approved maximum on Quartz is 32 MiB for regulated north. South needs its own signed approval.'],
  ['Elm import latency incident', 'The nearest-rank p95 was 1150 ms end to end across 20 imports. Four took over 900 ms. The final attempt alone gave 510 ms at p95.'],
  ['Cedar upload retry cap', 'In the Cedar incident, a two-attempt cap avoided 11 third attempts but lost seven successes. Three total attempts preserved every observed success.'],
  ['Production Iris canary replay', 'The Iris canary for production image f91c accepted 18634 rows. We counted 27 duplicate receipts and 4181 ms wall time before the trace expired.'],
  ['Billing pool default', 'The default 160 connection limit was unchanged for south. Look for an exception before applying the default elsewhere.'],
  ['New Parcel driver candidate', 'An early staging sweep with driver 3 and tiny payloads completed at batch 48 without rejection. Use the production trace to choose the deployed value.'],
  ['Iris canary after the rollout', 'Image 1f0a accepted 19212 rows in 3999 ms in production. It had 52 duplicate receipts.'],
  ['Review archive compression', 'Switching compression levels increased CPU usage on small exports. The archive job still uses the original setting.'],
  ['Retire the Slate export worker', 'Slate permits 64 MiB chunks for regulated south. Moving to Quartz requires a new review.'],
  ['Trace sampling for imports', 'Trace sampling occurs after an import completes. The incident export contains all attempts and all waits.']
]

module.exports = {tasks, files, notes}
