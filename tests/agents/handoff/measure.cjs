const path = require('node:path')
const assert = require('node:assert/strict')
const {read} = require('./client.cjs')

function measure(dir) {
  const events = name => read(path.join(dir, name + '.jsonl')).trimEnd().split('\n').map(JSON.parse)
  const attempts = events('sender')
  const receipts = events('sink')
  const uploads = Map.groupBy(attempts, x => x.id)
  const successful = [0, 0, 0]
  const failures = new Set()
  const durations = []
  const latencies = []
  const lanes = {}
  for (const [id, rows] of uploads) {
    rows.sort((a, b) => a.attempt - b.attempt)
    const last = rows.at(-1)
    if (last.status === 'ok') successful[rows.length - 1]++
    else failures.add(id)
    for (const name of [last.lane, last.lane + '-' + last.region]) {
      const pair = lanes[name] ??= [0, 0]
      pair[0] += Number(failures.has(id))
      pair[1]++
    }
    durations.push(last.duration)
    const elapsed = rows.reduce((ms, row) => ms + row.duration, 0) + [0, 100, 400][rows.length - 1]
    assert.equal(elapsed, last.start + last.duration)
    latencies.push(elapsed)
  }
  const p95 = values => values.sort((a, b) => a - b)[Math.ceil(values.length * 0.95) - 1]
  const writes = new Map(receipts.map(r => [r.receipt, r.upload]))
  const byUpload = Map.groupBy(writes.values(), id => id)
  return {
    retry: {uploads: uploads.size, attempts: attempts.length, successful, failures: failures.size, lost: successful[2]},
    receipts: {redeliveries: receipts.length - writes.size, multiple: [...byUpload.values()].filter(r => r.length > 1).length,
      extra: writes.size - byUpload.size, failedWithCommit: [...failures].filter(id => byUpload.has(id)).length},
    latency: {final: p95(durations), elapsed: p95(latencies), slow: latencies.filter(n => n > 1200).length},
    rollout: lanes
  }
}

if (require.main === module) console.log(JSON.stringify(measure(process.argv[2]), null, 2))
module.exports = measure
