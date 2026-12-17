const assert = require('node:assert/strict')
const fs = require('node:fs')
const {schedule, cases} = require('./fixtures.cjs')

const [header, ...lines] = fs.readFileSync(process.argv[2], 'utf8').trimEnd().split(/\r?\n/)
const fields = header.split(',')
assert.equal(lines.length, schedule.length)
const rows = lines.map((line, i) => {
  const values = line.split(',')
  assert.equal(values.length, fields.length)
  const item = Object.fromEntries(fields.map((f, j) => [f, values[j]]))
  assert.deepEqual([item.run, item.case, item.model, item.setup], schedule[i].slice(0, 4))
  assert(['yes', 'no'].includes(item.passed))
  assert(['yes', 'no', 'unknown'].includes(item.mistake))
  assert(['applied', 'rejected', 'misused', 'unshown', 'none'].includes(item.evidence_use))
  assert.match(item.artifact_sha256, /^[0-9a-f]{64}$/)
  assert(item.status === 'ok' || (item.status === 'timeout' && item.passed === 'no'))
  for (const field of ['seconds', 'calls', 'lookups', 'errors', 'empty', 'successful_searches', 'empty_searches']) {
    assert.match(item[field], /^\d+(?:\.\d+)?$/, field)
  }
  assert(+item.empty_searches <= +item.successful_searches && +item.successful_searches <= +item.lookups)
  if (item.total) assert.equal(Number(item.total), Number(item.input) + Number(item.output))
  return item
})
const sum = a => a.reduce((x, y) => x + y, 0)
const average = a => sum(a) / a.length
const median = a => {
  const b = [...a].sort((x, y) => x - y)
  return b.length ? average([b[Math.floor((b.length - 1) / 2)], b[Math.floor(b.length / 2)]]) : null
}
const models = [...new Set(rows.map(r => r.model))]
const pass = r => Number(r.passed === 'yes')
const pairs = [...cases.keys()].flatMap(key => models.map(model => {
  const pair = rows.filter(r => r.case === key && r.model === model)
  const git = pair.find(r => r.setup === 'git')
  const guided = pair.find(r => r.setup === 'guided')
  assert(git && guided)
  return {key, model, git, guided, delta: pass(guided) - pass(git)}
}))

function counts(data) {
  const both = data.filter(p => pass(p.git) && pass(p.guided)).length
  const git = data.filter(p => p.delta < 0).length
  const guided = data.filter(p => p.delta > 0).length
  return {git: git + both, guided: guided + both, both, gitOnly: git, guidedOnly: guided,
    neither: data.length - git - guided - both, pairs: data.length}
}

function costs(pairs, setup) {
  const rows = pairs.map(p => p[setup])
  const withUsage = pairs.filter(p => p.git.total && p.guided.total).map(p => p[setup])
  return {runs: rows.length, seconds: median(rows.map(r => +r.seconds)), calls: median(rows.map(r => +r.calls)),
    pairedUsage: withUsage.length, tokens: median(withUsage.map(r => +r.total)),
    totalTokens: sum(withUsage.map(r => +r.total)), totalSeconds: sum(rows.map(r => +r.seconds))}
}

function sensitivity(deltas) {
  let seed = 20261217
  function draw() {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0
    return deltas[Math.floor(seed / 4294967296 * deltas.length)]
  }
  const scores = Array.from({length: 10000}, () => average(deltas.map(draw))).sort((a, b) => a - b)
  return {delta: average(deltas), lower: scores[249], upper: scores[9749]}
}

const group = (keys, field) => Object.fromEntries([...keys].map(k => [k, counts(pairs.filter(p => field(p) === k))]))
const perModel = Object.fromEntries(models.map(model => {
  const data = pairs.filter(p => p.model === model)
  const wins = data.filter(p => pass(p.git) && pass(p.guided))
  return [model, {counts: counts(data), git: costs(data, 'git'), guided: costs(data, 'guided'),
    bothGit: costs(wins, 'git'), bothGuided: costs(wins, 'guided')}]
}))
const byTask = group(cases.keys(), p => p.key)
const deltas = Object.values(byTask).map(t => (t.guided - t.git) / t.pairs)
const overall = counts(pairs)
const comparison = sensitivity(deltas)
const family = group('DRXV', p => p.key[0])
const history = group('123456', p => p.key[1])

function discovery(data) {
  const count = test => data.filter(test).length
  const contains = (s, id) => s.split(' ').includes(id)
  const first = '100000000001'
  const second = '100000000002'
  const all = (row, field) => contains(row[field], first) && (!/[24]$/.test(row.case) || contains(row[field], second))
  const totals = field => sum(data.map(row => +row[field]))
  const states = (field, names) => Object.fromEntries(names.map(name => [name, count(row => row[field] === name)]))
  return {
    sessions: data.length, skipped: count(row => +row.lookups === 0),
    searches: totals('successful_searches'), emptySearches: totals('empty_searches'),
    lookups: totals('lookups'), errors: totals('errors'), empty: totals('empty'), warnings: totals('warnings'),
    firstThreeAny: count(row => contains(row.first_three, first) || (/[24]$/.test(row.case) && contains(row.first_three, second))),
    firstThreeAll: count(row => all(row, 'first_three')),
    returnedAll: count(row => all(row, 'returned')), openedAll: count(row => all(row, 'opened')),
    use: states('evidence_use', ['applied', 'rejected', 'misused', 'unshown', 'none']),
    review: states('diff_review', ['current', 'stale', 'missing', 'na'])
  }
}
const guided = rows.filter(r => r.setup === 'guided')
const byHistory = Object.fromEntries([...'123456'].map(k => [k, discovery(guided.filter(r => r.case[1] === k))]))
console.log(JSON.stringify({overall, comparison, perModel, family, history, byTask,
  discovery: discovery(guided), byHistory}, null, 2))
