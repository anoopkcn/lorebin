const assert = require('node:assert/strict')
const {validIds, validResult, phases, variants, maxBytes, limit, digest, bytes} = require('./suite.cjs')

function snapshot(events) {
  assert(Array.isArray(events) && events.every(e => Number.isSafeInteger(e.source) && typeof e.text === 'string'), 'Invalid snapshot')
  return digest(events.map(e => [e.source, e.text]).sort(([a], [b]) => a - b))
}

function gradeState(item, row) {
  const valid = !row.error && phases.every(p => /^[a-f0-9]{64}$/.test(row.snapshots?.[p]))
  const current = item.events.with(item.correction.source - 1, item.correction)
  const initial = snapshot(item.events)
  const expected = [initial, initial, snapshot(current), snapshot(current.filter(e => e.source !== item.correction.source))]
  const checks = Object.fromEntries(phases.map((p, i) => [p, row.snapshots?.[p] === expected[i]]))
  return {valid, ...checks, persisted: valid && phases.every(p => checks[p])}
}

function gradeRank(item, row) {
  const eligible = item.sets[0].length > 0
  const legal = !row.error && validIds(row.hits, item.events.length) && row.hits.length <= limit
  const size = legal ? bytes(row.hits.map(n => item.events[n - 1])) : null
  const valid = legal && size <= maxBytes
  const hits = valid ? row.hits : []
  if (!eligible) return {valid, size, empty: valid && hits.length === 0}
  const index = hits.findIndex(n => item.sets.some(ids => ids.includes(n)))
  return {valid, size, first: index === 0, reciprocal: index < 0 ? 0 : 1 / (index + 1),
    complete: item.sets.some(ids => ids.every(n => hits.includes(n)))}
}

function gradeAnswer(item, row) {
  const correct = !row.error && row.result === item.result
  const valid = !row.error && validResult(row.result) && validIds(row.sources, item.events.length)
  const supported = valid && item.sets.some(ids => ids.length === row.sources.length && ids.every(n => row.sources.includes(n)))
  const expected = Number.isInteger(item.result) ? 'known' : item.result
  const result = {expected, valid, correct, grounded: correct && supported}
  if (row.seen !== undefined) {
    assert(validIds(row.seen, item.events.length), 'Invalid reader packet')
    result.delivered = result.grounded && row.sources.every(n => row.seen.includes(n))
  }
  return result
}

const checks = {state: gradeState, rank: gradeRank, answer: gradeAnswer}

function align(items, rows) {
  assert(Array.isArray(rows) && rows.length === items.length, 'Submit one row per case, including failed attempts')
  const byId = new Map(rows.map(row => [row.id, row]))
  assert.equal(byId.size, rows.length, 'Duplicate case ID')
  return items.map(({id}) => {
    assert(byId.has(id), 'Missing case ' + id)
    return byId.get(id)
  })
}

function score(suite, mode, rows) {
  assert(Object.hasOwn(checks, mode), 'Expected rank, answer or state')
  const items = mode === 'state' ? suite.states : suite.cases
  const grades = align(items, rows).map((row, i) => {
    const item = items[i]
    return {id: item.id, name: item.name, variant: item.variant, ...checks[mode](item, row)}
  })
  const totals = {}
  function count(key, selected = grades.filter(g => key in g), field = key) {
    totals[key] = [selected.filter(g => g[field]).length, selected.length]
  }
  count('valid')
  if (mode === 'rank') {
    for (const key of ['first', 'complete', 'empty']) count(key)
  } else if (mode === 'state') {
    for (const key of [...phases, 'persisted']) count(key)
  } else {
    count('correct')
    count('grounded')
    if (grades.some(g => 'delivered' in g)) {
      assert(grades.every(g => 'delivered' in g), 'Missing reader packets')
      count('delivered')
    }
    for (const status of ['known', 'unknown', 'conflict']) count(status, grades.filter(g => g.expected === status), 'correct')
    const base = new Map(grades.filter(g => g.variant === 'base').map(g => [g.name, g.correct]))
    for (const variant of variants.slice(1)) {
      const pairs = grades.filter(g => g.variant === variant).map(g => ({both: g.correct && base.get(g.name)}))
      count(variant, pairs, 'both')
    }
  }
  return {totals, grades}
}

module.exports = {score, align, snapshot}
