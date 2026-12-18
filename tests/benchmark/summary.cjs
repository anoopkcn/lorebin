const assert = require('node:assert/strict')
const {isDeepStrictEqual} = require('node:util')
const {align, score} = require('../../benchmark/grade.cjs')
const {table} = require('../../benchmark/report.cjs')
const {mistype} = require('./measure.cjs')

const ratio = pair => pair[1] ? pair.join('/') : 'n/a'
const key = item => item.name + '/' + item.variant

function paired(clean, typo) {
  const cases = typo.data.cases
  const rows = align(cases, typo.rank.rows)
  const byName = new Map(cases.map((item,i) => [key(item), {item, row:rows[i], grade:typo.rank.grades[i]}]))
  const original = align(clean.data.cases, clean.rank.rows)
  const corrected = [0, original.length], same = [0, original.length]
  const lostFirst = [], lostComplete = []
  for (const [i, item] of clean.data.cases.entries()) {
    const {word, typo, question} = mistype(item.question)
    const other = byName.get(key(item))
    assert.equal(other.item.question, question)
    const grade = clean.rank.grades[i]
    if (other.grade.valid && other.row.stdout.startsWith('Spelling: ' + typo + ' -> ' + word + '\n')) corrected[0]++
    if (grade.valid && other.grade.valid && isDeepStrictEqual(original[i].hits, other.row.hits)) same[0]++
    if (grade.first && !other.grade.first) lostFirst.push(key(item))
    if (grade.complete && !other.grade.complete) lostComplete.push(key(item))
  }
  return {corrected, same, lostFirst, lostComplete}
}

function probes(data, rank) {
  const cases = data.cases.filter(item => item.variant === 'base').map(item => ({...item, sets:[[]]}))
  const rows = rank.rows.flatMap(row => row.unrelated ? [row.unrelated] : [])
  const {totals, grades} = score({cases}, 'rank', rows)
  assert.equal(totals.valid[0], cases.length, 'Invalid unrelated search')
  return {rows, grades, empty:totals.empty, irrelevant:rows.reduce((n,row) => n + row.hits.length, 0)}
}

function compareProbes(data, previous, current) {
  const before = probes(data, previous)
  const after = probes(data, current)
  const gains = [], losses = []
  for (const [i, grade] of after.grades.entries()) {
    if (grade.empty === before.grades[i].empty) continue
    if (grade.empty) gains.push(grade.name)
    else losses.push(grade.name)
  }
  return {gains, losses, before:before.rows, after:after.rows}
}

function outputCost({manifest, rows, totals}) {
  const bytes = rows.reduce((n,row) => n + row.bytes, 0)
  const tokens = manifest.encoding ? rows.reduce((n,row) => n + row.tokens, 0) : Math.ceil(bytes / 4)
  const successes = totals.complete[0]
  return {bytes, tokens, perSuccess:successes ? tokens / successes : null, encoding:manifest.encoding || 'estimate'}
}

function reader({data, answers}) {
  const {grades, stats, totals} = answers
  const rows = align(data.cases, answers.rows)
  const correct = [0, rows.length], cited = [0, rows.length], abstained = [0, totals.unknown[1]]
  for (const [i, grade] of grades.entries()) {
    if (!grade.valid || !grade.correct) continue
    correct[0]++
    if (!grade.grounded || !rows[i].sources.every(id => rows[i].visible.includes(id))) continue
    cited[0]++
    if (grade.expected === 'unknown') abstained[0]++
  }
  return {valid:totals.valid, correct, cited, abstained, followUps:stats.calls - rows.length,
    input:stats.input, output:stats.output, tokens:stats.tokens}
}

function summary(clean, typo) {
  function searches(run) {
    const {rank} = run
    return {...rank.totals, ...outputCost(rank), mrr:rank.stats.mrr,
      medianReadMs:rank.stats.medianReadMs, p95ReadMs:rank.stats.p95ReadMs,
      reader:run.answers ? reader(run) : undefined}
  }
  const {empty, irrelevant} = probes(clean.data, clean.rank)
  return {clean:searches(clean), typo:searches(typo), spelling:paired(clean, typo), unrelated:{empty, irrelevant}}
}

function render({clean, typo, spelling, unrelated}) {
  const variants = [['Original', clean], ['One typo', typo]]
  const estimated = clean.encoding === 'estimate'
  const {corrected, same, lostFirst, lostComplete} = spelling
  const blocks = [
    '## Lorebin CLI output',
    table(['Question', 'Useful first', 'Complete in three', 'MRR', 'Bytes', estimated ? 'Est. tokens' : 'Tokens',
      estimated ? 'Est. tokens/success' : 'Tokens/success', 'Read p50 ms', 'Read p95 ms'],
    variants.map(([name,r]) => [name, ratio(r.first), ratio(r.complete), r.mrr.toFixed(3), r.bytes, r.tokens,
      r.perSuccess?.toFixed(1) ?? 'n/a', r.medianReadMs, r.p95ReadMs])),
    estimated ? 'Tokens are estimated at four bytes each. For exact counts, run npm ci --prefix tests/benchmark --ignore-scripts.' :
      'Tokens use ' + clean.encoding + '. Tokens per success include all output divided by complete searches.',
    '## Typo resistance',
    table(['Corrected word', 'Same ranking', 'Lost useful first', 'Lost complete evidence'],
      [[ratio(corrected), ratio(same), lostFirst.length, lostComplete.length]])
  ]
  if (lostFirst.length) blocks.push('Lost a useful first result on ' + lostFirst.join(', ') + '.')
  if (lostComplete.length) blocks.push('Lost complete evidence on ' + lostComplete.join(', ') + '.')
  blocks.push('## Knowledge gaps',
    table(['Empty on gaps', 'Empty on gaps with typo', 'Empty on unrelated histories', 'Irrelevant notes'],
      [[ratio(clean.empty), ratio(typo.empty), ratio(unrelated.empty), unrelated.irrelevant]]))
  if (clean.reader) blocks.push('## Reader',
    table(['Question', 'Valid', 'Correct', 'Exact visible citations', 'Abstained on gaps', 'Follow-ups', 'Input tokens', 'Output tokens', 'Total tokens'],
      variants.map(([name,{reader:r}]) => [name, ratio(r.valid), ratio(r.correct), ratio(r.cited), ratio(r.abstained),
        r.followUps, r.input ?? 'n/a', r.output ?? 'n/a', r.tokens ?? 'n/a'])))
  return blocks.join('\n\n')
}

module.exports = {summary, render, compareProbes}
