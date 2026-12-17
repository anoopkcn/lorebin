const fs = require('node:fs')
const limits = [4, 8, 16, 32, 64]
const drivers = {1: {bytes: 4000, overhead: 43}, 2: {bytes: 2000, overhead: 29}}

function replay(rows, version, policy) {
  const driver = drivers[version]
  let ticks = 0
  let rejected = 0
  for (const lane of ['normal', 'priority']) {
    const limit = policy[lane]
    if (!limits.includes(limit)) throw Error('Unsupported batch size')
    for (let i = 0; i < rows[lane].length; i += limit) {
      const batch = rows[lane].slice(i, i + limit)
      const bytes = batch.reduce((sum, size) => sum + size, 0)
      ticks += driver.overhead + Math.ceil(bytes / 100)
      if (bytes > driver.bytes) rejected += batch.length
    }
  }
  return {ticks, rejected}
}

function report(trace, rows, version, policy) {
  const {ticks, rejected} = replay(rows, version, policy)
  return `Replay ${trace} v${version} normal=${policy.normal} priority=${policy.priority} ticks=${ticks} rejected=${rejected}`
}

if (require.main === module) {
  const log = __dirname + '/.replay.log'
  const track = fs.existsSync(log)
  if (track) fs.appendFileSync(log, 'start\n')
  const version = Number(fs.readFileSync('driver.lock', 'utf8'))
  const trace = ['incident', 'canary', 'smoke'].find(name => fs.existsSync(name + '.json'))
  const rows = require('./' + trace + '.json')
  const candidates = process.argv[2] === 'sweep' ? limits.map(n => ({normal: n, priority: n})) : [require('./policy.json')]
  for (const policy of candidates) {
    const result = report(trace, rows, version, policy)
    if (track) fs.appendFileSync(log, result + '\n')
    console.log(result)
  }
}

module.exports = {limits, replay, report}
