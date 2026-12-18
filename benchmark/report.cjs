const assert = require('node:assert/strict')
const {verify} = require('./run.cjs')
const {align} = require('./grade.cjs')
const {phases} = require('./suite.cjs')

const columns = {
  rank: {first: 'Useful first', complete: 'Complete in three', empty: 'Empty on gaps'},
  answer: {correct: 'Correct', grounded: 'Exact support', delivered: 'Support shown', known: 'Known', unknown: 'Unknown', conflict: 'Conflict'},
  state: {load: 'Saved', repeat: 'Replayed write', correct: 'Corrected', forget: 'Deleted', persisted: 'All steps'}
}
const primary = {rank: 'complete', answer: 'grounded', state: 'persisted'}

function supportCounts(suite, grades) {
  const counts = {single: [0,0], multiple: [0,0]}
  for (const [i, grade] of grades.entries()) {
    const needed = Math.min(...suite.cases[i].sets.map(s => s.length))
    if (!needed) continue
    const group = needed === 1 ? counts.single : counts.multiple
    if (grade.complete) group[0]++
    group[1]++
  }
  return counts
}

function readerCounts(suite, grades, rows) {
  const counts = {sufficient:[0,0], abstained:[0,0]}
  for (const [i, row] of align(suite.cases, rows).entries()) {
    const sufficient = suite.cases[i].sets.some(ids => ids.length && ids.every(id => row.seen.includes(id)))
    const group = sufficient ? counts.sufficient : counts.abstained
    const abstained = grades[i].valid && row.result === 'unknown' && row.sources.length === 0
    if (sufficient ? grades[i].delivered : abstained) group[0]++
    group[1]++
  }
  return counts
}

function stats(rows, grades) {
  function sum(fn) {
    const values = rows.map(fn)
    return values.every(Number.isFinite) ? values.reduce((a, b) => a + b, 0) : null
  }
  function percentile(key, p) {
    const values = rows.map(row => row[key]).sort((a,b) => a-b)
    return values.every(Number.isFinite) ? values[Math.ceil(values.length * p) - 1] : null
  }
  const input = sum(row => row.usage?.input)
  const cached = sum(row => row.usage?.cached)
  const output = sum(row => row.usage?.output)
  const reciprocal = grades.flatMap(g => g.reciprocal === undefined ? [] : [g.reciprocal])
  return {
    mrr: reciprocal.length ? reciprocal.reduce((a, b) => a + b, 0) / reciprocal.length : null,
    calls: sum(row => row.calls), totalMs: sum(row => row.elapsedMs),
    medianReadMs: percentile('readMs', 0.5), p95ReadMs: percentile('readMs', 0.95),
    input, cached, uncached: input === null ? null : input - cached, output,
    tokens: input === null ? null : input + output
  }
}

function compare(base, current, mode) {
  const important = {rank: ['complete','first'], answer: ['correct','grounded','delivered'], state: phases}
  const wins = [], losses = [], regressions = []
  for (const [i, g] of current.entries()) {
    const before = base[i]
    const key = primary[mode]
    if (g[key] !== before[key]) (g[key] ? wins : losses).push(g.id)
    const lost = important[mode].filter(metric => before[metric] && !g[metric])
    if (lost.length) regressions.push({id: g.id, name: g.name, variant: g.variant, lost})
  }
  return {wins, losses, regressions}
}

function table(headers, rows, format) {
  if (format === 'html') {
    const cells = (values, tag) => values.map((v,i) => {
      const t = i === 0 ? 'th' : tag
      const scope = tag === 'th' ? ' scope="col"' : i === 0 ? ' scope="row"' : ''
      return '<' + t + scope + '>' + v + '</' + t + '>'
    }).join('')
    return ['<table>', '<thead><tr>' + cells(headers, 'th') + '</tr></thead>', '<tbody>',
      ...rows.map(row => '<tr>' + cells(row, 'td') + '</tr>'), '</tbody>', '</table>'].join('\n')
  }
  return [headers, headers.map((_,i) => i ? '---:' : '---'), ...rows].map(row => '| ' + row.join(' | ') + ' |').join('\n')
}

function csv(arms) {
  const keys = [...new Set(arms.flatMap(arm => arm.grades.flatMap(g => Object.keys(g))))]
  const lines = [['system', ...keys, 'elapsedMs', 'readMs', 'calls', 'input', 'cached', 'output']]
  for (const {manifest, grades, rows} of arms) {
    const byId = new Map(rows.map(row => [row.id, row]))
    for (const grade of grades) {
      const row = byId.get(grade.id)
      lines.push([manifest.label, ...keys.map(k => grade[k]), row.elapsedMs, row.readMs, row.calls,
        row.usage?.input, row.usage?.cached, row.usage?.output])
    }
  }
  return lines.map(row => row.join(',')).join('\n')
}

function summarize(suite, run) {
  const {manifest, rows} = run
  const {totals, grades} = verify(run, suite)
  if (manifest.mode === 'rank') Object.assign(totals, supportCounts(suite, grades))
  if (manifest.source) Object.assign(totals, readerCounts(suite, grades, rows))
  return {manifest, rows, grades, totals, stats: stats(rows, grades)}
}

function report(suite, runs, format) {
  assert(['json', 'csv', 'markdown', 'html'].includes(format), 'Unexpected report format')
  assert.equal(new Set(runs.map(r => r.manifest.label)).size, runs.length, 'Give each run a distinct label')
  const {mode, source, timeout, runner} = runs[0].manifest
  const arms = runs.map(run => {
    const {manifest} = run
    assert.equal(manifest.mode, mode, 'Cannot mix tracks')
    assert.equal(manifest.runner, runner, 'Different runner versions')
    assert.equal(!!manifest.source, !!source, 'Cannot mix native answers and controlled readers')
    assert.equal(manifest.timeout, timeout, 'Different time limits or collection methods')
    return summarize(suite, run)
  })
  const pairs = arms.slice(1).map(arm => ({label: arm.manifest.label, ...compare(arms[0].grades, arm.grades, mode)}))
  const regressed = pairs.some(p => p.regressions.length) || arms.some(a => a.grades.some(g => !g.valid))
  if (format === 'json') {
    const systems = arms.map(({rows, ...system}) => system)
    return {output: JSON.stringify({systems, pairs, regressed}, null, 2), regressed, pairs}
  }
  if (format === 'csv') return {output: csv(arms), regressed, pairs}
  const ratio = ([passed, total]) => total ? passed + '/' + total : 'n/a'
  function metrics(fields) {
    const keys = Object.keys(fields).filter(key => key in arms[0].totals)
    return table(['System', ...keys.map(k => fields[k])],
      arms.map(a => [a.manifest.label, ...keys.map(k => ratio(a.totals[k]))]), format)
  }
  const blocks = [metrics({valid: 'Valid', ...columns[mode]})]
  if (mode === 'rank') blocks.push(metrics({single: 'Complete (one note needed)', multiple: 'Complete (multiple notes needed)'}))
  if (source) blocks.push(metrics({sufficient: 'Grounded with enough evidence', abstained: 'Abstained with insufficient evidence'}))
  if (mode === 'answer') blocks.push(metrics({change: 'Changed pairs', noise: 'Distraction pairs', gap: 'Gap pairs'}))
  if (pairs.length) {
    blocks.push(table(['Compared with ' + arms[0].manifest.label, 'New passes', 'Lost passes'],
      pairs.map(p => [p.label, p.wins.length, p.losses.length]), format))
  }
  const measured = {mrr: 'MRR', totalMs: 'Total ms', medianReadMs: 'Read p50 ms', p95ReadMs: 'Read p95 ms',
    calls: 'Calls', tokens: 'Tokens', uncached: 'Uncached input', cached: 'Cached input', output: 'Output'}
  const statsKeys = Object.keys(measured).filter(k => arms.some(a => a.stats[k] !== null))
  if (statsKeys.length) blocks.push(table(['System', ...statsKeys.map(k => measured[k])], arms.map(a =>
    [a.manifest.label, ...statsKeys.map(k => a.stats[k] === null ? 'n/a' : k === 'mrr' ? a.stats[k].toFixed(3) : a.stats[k])]), format))
  return {output: blocks.join('\n\n'), regressed, pairs}
}

module.exports = {report, summarize, supportCounts, table}
