const {flat} = require('./cases.cjs')

function grade(item, results) {
  if (!item.needs.length) return {quiet: results.length === 0}
  const holds = ({id, text}) => results.some(result => result.id === id &&
    flat([result.title, ...result.passages].join('\n')).includes(flat(text)))
  const sources = new Set(item.needs.flat().map(need => need.id))
  return {
    first: results.length > 0 && sources.has(results[0].id),
    found: item.needs.some(set => set.every(need => results.some(result => result.id === need.id))),
    complete: item.needs.some(set => set.every(holds))
  }
}

function tally(rows, field, filter = () => true) {
  const chosen = rows.filter(row => field in row.grade && filter(row))
  return [chosen.filter(row => row.grade[field]).length, chosen.length]
}

function lostCases(before, after) {
  const key = row => row.id + ':' + (row.wording ?? '')
  const old = new Map(before.map(row => [key(row), row]))
  return after.flatMap(row => Object.keys(row.grade)
    .filter(field => old.get(key(row))?.grade[field] && !row.grade[field])
    .map(field => `${row.id}${row.wording ? ` (${row.wording})` : ''}: ${field}`))
}

function percentile(values, share) {
  const sorted = [...values].sort((a, b) => a - b)
  return sorted[Math.max(0, Math.ceil(share * sorted.length) - 1)]
}

module.exports = {grade, tally, lostCases, percentile}
