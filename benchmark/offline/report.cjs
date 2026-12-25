const {tally} = require('./score.cjs')

const names = {
  lorebin: 'Lorebin', focused: 'Lorebin with `--follow`', previous: 'Previous Lorebin', 'previous-focused': 'Previous with `--follow`',
  bm25: 'BM25', 'bm25-ten': 'BM25, ten records', overlap: 'Word overlap', 'git-log': 'Git log', 'file-path': 'File path',
  links: 'Links without verbs', 'unlinked-three': 'No links, three', 'unlinked-six': 'No links, six',
  expanded: 'No links, `--expand`', 'previous-expanded': 'Previous without links, `--expand`', 'bm25-six': 'BM25, six records'
}
const mistakes = {
  'link-command': 'Wrong link verb in a command',
  'link-in-file': 'Wrong link verb in a hand-edited file',
  'invalid-property': 'Property on an incompatible link',
  exception: 'Exception with different fields or types',
  'changed-rule': 'Main rule changed without its exception',
  'name-one-edit': 'Misspelled name, one edit',
  'name-two-edits': 'Misspelled name, two edits',
  'name-no-index': 'Misspelled name, no search index yet',
  'field-one-edit': 'Misspelled field, one edit',
  'field-two-edits': 'Misspelled field, two edits'
}
const valid = {'valid-link': 'Correct link', 'valid-property': 'Property on a compatible link', 'valid-exception': 'Correct exception', 'valid-name': 'New or similar name', 'valid-field': 'Custom field'}

function table(head, rows, align = '---:') {
  const line = cells => '| ' + cells.join(' | ') + ' |'
  return [line(head), line(head.map((_, i) => i ? align : '---')), ...rows.map(line)].join('\n')
}

function comparison(rows, measures) {
  const methods = Object.keys(names).filter(name => rows.some(row => row.method === name))
  const cell = (method, field, test) => {
    const [passed, total] = tally(rows.filter(row => row.method === method), field, test)
    return total ? `${passed}/${total}` : '-'
  }
  return table(['Measure', ...methods.map(name => names[name])],
    measures.map(([label, field, test]) => [label, ...methods.map(name => cell(name, field, test))]))
}

function traceTables(rows) {
  const authored = variant => row => row.wording === 'given' && row.variant === variant
  const own = split => row => row.set === 'project' && row.split === split
  const question = row => row.wording === 'question'
  const groups = [['Complete links', authored('clean')], ['One needed link missing', authored('missing')], ['One wrong link added', authored('wrong')],
    ['Needed link replaced by a citation', authored('cited')], ['Missing link and a wrong citation', authored('misleading')],
    ['Project records, open half', row => row.wording === 'given' && own('open')(row)], ['Project records, held-out half', row => row.wording === 'given' && own('held')(row)],
    ['Question only, complete links', row => question(row) && row.variant === 'clean'],
    ['Question only, open half', row => question(row) && own('open')(row)], ['Question only, held-out half', row => question(row) && own('held')(row)]]
  const methods = Object.keys(names).filter(name => rows.some(row => row.method === name))
  const share = (name, test, part, whole) => {
    const chosen = rows.filter(row => row.method === name && test(row))
    const sum = field => chosen.reduce((n, row) => n + row[field], 0)
    return `${sum(part)}/${sum(whole)}`
  }
  const counts = (part, whole) => table(['Set', ...methods.map(name => names[name])], groups.map(([label, test]) => [label, ...methods.map(name => share(name, test, part, whole))]))
  return ['### Questions with every needed record and no extras', comparison(rows, groups.map(([label, test]) => [label, 'exact', test])),
    '### Questions with every needed record', comparison(rows, groups.map(([label, test]) => [label, 'complete', test])),
    '### Needed records found out of all needed records', counts('hits', 'needed'),
    '### Needed records found out of all returned records', counts('hits', 'returned')]
}

function checkTables(rows, method) {
  const outcomes = ['blocked', 'warned', 'fix', 'review', 'improve', 'missed']
  const counts = (kinds, heads) => table(['Case', ...heads, 'Total'], Object.entries(kinds).map(([kind, label]) => {
    const chosen = rows.filter(row => row.method === method && row.kind === kind)
    return [label, ...outcomes.map(outcome => chosen.filter(row => row.outcome === outcome).length), chosen.length]
  }))
  return [`### ${names[method]}`, counts(mistakes, ['Blocked', 'Warned on save', 'Fix', 'Review', 'Improve', 'Missed']),
    'The same checks on valid changes should stay quiet.', counts(valid, ['Blocked', 'Warned on save', 'Fix', 'Review', 'Improve', 'Quiet'])]
}

function markdown(run) {
  const {binaries, machine} = run
  const of = area => run.rows.filter(row => row.area === area)
  const original = row => row.wording === 'original'
  const versions = Object.entries(binaries).map(([name, info]) => `${names[name]} is ${info.version}`).join('. ')
  const parts = ['# Offline benchmark results',
    `${versions}. Run on ${machine.cpu} (${machine.platform}) with Node.js ${machine.node}, ${run.created.slice(0, 10)}.`]
  const add = (area, title, build) => {
    if (of(area).length) parts.push('## ' + title, ...build(of(area)))
  }
  add('find', 'Find', rows => [comparison(rows, [
    ['Project questions, complete evidence', 'complete', row => original(row) && row.set === 'project'],
    ['Project questions, open half', 'complete', row => original(row) && row.set === 'project' && row.split === 'open'],
    ['Project questions, held-out half', 'complete', row => original(row) && row.set === 'project' && row.split === 'held'],
    ['Project questions, right record in top three', 'found', row => original(row) && row.set === 'project'],
    ['Project questions, right record first', 'first', row => original(row) && row.set === 'project'],
    ['Project questions with a typo, complete evidence', 'complete', row => !original(row) && row.set === 'project'],
    ['Unrelated questions, nothing returned', 'quiet', row => row.set === 'unrelated'],
    ['Unrelated questions, held-out half', 'quiet', row => row.set === 'unrelated' && row.split === 'held'],
    ['Engineering histories, complete evidence', 'complete', row => original(row) && row.set === 'engineering'],
    ['Engineering histories with a typo, complete evidence', 'complete', row => !original(row) && row.set === 'engineering']
  ])])
  add('decide', 'Decide', rows => [comparison(rows, [
    ['Settled value returned', 'correct', row => row.kind === 'value'],
    ['Unknown reported', 'correct', row => row.kind === 'unknown'],
    ['Conflict reported', 'correct', row => row.kind === 'conflict']
  ])])
  add('notice', 'Notice', rows => [comparison(rows, [
    ['Code change, affected record in top three', 'found', row => row.kind === 'diff'],
    ['Code change, affected record first', 'first', row => row.kind === 'diff'],
    ['Check due, reported', 'correct', row => row.kind === 'due'],
    ['Check not due, stays quiet', 'correct', row => row.kind === 'not-due']
  ])])
  add('check', 'Check', rows => Object.keys(binaries).flatMap(method => checkTables(rows, method)))
  add('trace', 'Trace', traceTables)
  add('typed', 'Typed links', rows => {
    const all = split => row => row.split === split
    const kind = name => row => row.split === 'held' && row.kind === name
    const methods = Object.keys(names).filter(name => rows.some(row => row.method === name))
    const totals = methods.flatMap(method => ['open', 'held'].map(split => {
      const selected = rows.filter(row => row.method === method && row.split === split)
      const sum = field => selected.reduce((n, row) => n + row[field], 0)
      return [names[method], split, sum('hits') + '/' + sum('needed'), sum('returned') - sum('hits')]
    }))
    return ['### Questions with every needed record', comparison(rows, [
      ['Open projects', 'complete', all('open')], ['Held-out projects', 'complete', all('held')],
      ['Held-out, why', 'complete', kind('why')], ['Held-out, what is affected', 'complete', kind('affects')],
      ['Held-out, what came of it', 'complete', kind('result')], ['Held-out, one record', 'complete', kind('single')]
    ]), '### Records returned across questions', table(['Method', 'Split', 'Needed records found', 'Unrelated records'], totals)]
  })
  add('weak', 'Weak matches', rows => {
    const of = (kind, split) => row => row.kind === kind && row.split === split
    return ['Questions the project cannot answer, marked weak or returned empty:', comparison(rows, [
      ['From another project, open', 'warned', of('other', 'open')], ['From another project, held-out', 'warned', of('other', 'held')],
      ['Unrelated to Lorebin, open', 'warned', of('unrelated', 'open')], ['Unrelated to Lorebin, held-out', 'warned', of('unrelated', 'held')],
      ['On the invented project\'s own topic, open', 'warned', of('near', 'open')], ['On the invented project\'s own topic, held-out', 'warned', of('near', 'held')],
      ['About Lorebin, open', 'warned', of('unanswered', 'open')]
    ]), 'Answers that include a needed record, not marked weak:', comparison(rows, [
      ['Open', 'trusted', of('own', 'open')], ['Held-out', 'trusted', of('own', 'held')]
    ])]
  })
  if (run.cost.length) {
    parts.push('## Cost', table(['Records', 'Build', 'Index (ms)', 'Median recall (ms)', 'p95 recall (ms)', 'Mean printed bytes', 'Complete evidence'],
      run.cost.map(row => [row.records, names[row.method], Math.round(row.indexMs), row.medianMs.toFixed(1), row.p95Ms.toFixed(1), Math.round(row.printedBytes), `${row.complete}/${row.questions}`])))
  }
  if (run.lost) parts.push('## Cases lost since the previous build', run.lost.length ? run.lost.map(text => '- ' + text).join('\n') : 'None.')
  return parts.join('\n\n') + '\n'
}

module.exports = {markdown}
