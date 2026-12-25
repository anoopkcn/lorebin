const test = require('node:test')
const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const cases = require('./cases.cjs')
const methods = require('./methods.cjs')
const {grade, tally, lostCases, percentile} = require('./score.cjs')
const {withTemp} = require('./run.cjs')

const need = (id, text) => ({id, text})
const result = (id, ...passages) => ({id, title: 'T', passages})

test('every case has valid evidence', () => {
  cases.checkCases([...cases.projectCases(), ...cases.engineeringCases()])
  const held = set => cases.projectCases().filter(item => item.set === set && item.split === 'held').length
  assert.equal(held('project'), 18)
  assert.equal(held('unrelated'), 12)
  assert.equal(new Set(cases.project.unanswered).size, 10)
})

test('project evidence appears word for word in the pinned records', () => {
  const root = path.resolve(__dirname, '../..')
  for (const {source, evidence} of cases.project.questions) {
    const file = `${cases.project.revision}:.lorebin/records/${source}/RECORD.md`
    const text = execFileSync('git', ['-C', root, 'show', file], {encoding: 'utf8'})
    assert(cases.flat(text).includes(cases.flat(evidence)), source)
  }
})

test('a misspelling swaps two different letters in one word', () => {
  assert.equal(cases.mistype('Why did the reader fail?'), 'Why did the reaedr fail?')
})

test('evidence counts only in the right record and in full', () => {
  const item = {needs: [[need('a', 'one two'), need('b', 'three')], [need('c', 'four')]]}
  assert.deepEqual(grade(item, [result('a', 'one\n two'), result('b', 'three')]), {first: true, found: true, complete: true})
  assert.deepEqual(grade(item, [result('x', 'four'), result('c', 'fou')]), {first: false, found: true, complete: false})
  assert.deepEqual(grade(item, [result('a', 'one two')]), {first: true, found: false, complete: false})
  assert.deepEqual(grade(item, []), {first: false, found: false, complete: false})
  assert.deepEqual(grade({needs: []}, []), {quiet: true})
  assert.deepEqual(grade({needs: []}, [result('a')]), {quiet: false})
})

test('a lost case is reported even when another case improves', () => {
  const row = (id, complete) => ({id, wording: 'original', grade: {complete}})
  assert.deepEqual(lostCases([row('a', true), row('b', false)], [row('a', false), row('b', true)]), ['a (original): complete'])
  assert.deepEqual(tally([row('a', true), row('b', false)], 'complete'), [1, 2])
  assert.equal(percentile([4, 1, 3, 2], 0.5), 2)
  assert.equal(percentile([4, 1, 3, 2], 0.95), 4)
})

test('oversized or repeated results are rejected', () => {
  assert.throws(() => methods.checkResults([result('a', 'x'.repeat(2401))]), /byte budget/)
  assert.throws(() => methods.checkResults([result('a'), result('a')]), /Repeated/)
  assert.throws(() => methods.checkResults(['a', 'b', 'c', 'd'].map(id => result(id))), /Too many/)
})

for (const name of ['bm25', 'overlap', 'gitLog']) {
  test(name + ' finds a note and stays within the budget', () => withTemp(home => {
    const dir = path.join(home, 'project')
    fs.mkdirSync(dir)
    const notes = [need('000000000001', 'The importer drops the final row.'), need('000000000002', 'Disk space ran out. ' + 'y'.repeat(2300)),
      need('000000000003', 'The queue holds eight jobs.')]
    notes.forEach((note, i) => cases.writeRecord(dir, note, i))
    const search = methods[name](dir, home)
    const results = search('Which row does the importer drop?')
    methods.checkResults(results)
    assert(grade({needs: [[notes[0]]]}, results).complete)
    methods.checkResults(search('disk importer queue'))
    assert.deepEqual(search('zebra'), [])
  }))
}

test('misspellings change the name and keep valid names apart', () => {
  const {misspell} = require('./check.cjs')
  for (const name of ['csv.rows', 'lane', 'verify', 'SUBJECT', 'DATA']) {
    const edits = misspell(name)
    assert.equal(edits.filter(item => item.kind === 'one-edit').length, 4, name)
    assert.equal(new Set(edits.map(item => item.changed)).size, edits.length, name)
    assert(edits.every(item => item.changed !== name))
  }
})

test('every code change applies once to the pinned source and cites pinned records', () => {
  const {diffs} = require('./structured.cjs')
  const root = path.resolve(__dirname, '../..')
  const show = file => execFileSync('git', ['-C', root, 'show', `${cases.project.revision}:${file}`], {encoding: 'utf8', maxBuffer: 1 << 26})
  for (const {id, sources, file, from, to} of diffs) {
    assert.equal(show(file).split(from).length, 2, id)
    assert.notEqual(from, to, id)
    for (const source of sources) show(`.lorebin/records/${source}/RECORD.md`)
  }
})

test('trace variants use known memories and keep the intended citation direction', () => {
  const trace = require('./trace.cjs')
  const {records, questions, project} = trace.cases
  const known = new Set(records.map(record => record.key))
  assert.equal(known.size, records.length)
  for (const item of questions) {
    for (const key of [item.start, ...item.needs, item.wrong[0], item.wrong[2]]) assert(known.has(key), item.id + ': ' + key)
    assert(!item.needs.includes(item.start), item.id)
    const reached = (variant, kind) => trace.followLinks(trace.linksFor(item, variant).map(([source, , target]) => [source, target]), item.start, kind)
    assert.equal(trace.linksFor(item, 'missing').length + 2, trace.linksFor(item, 'wrong').length, item.id)
    const other = item.wrong[0] === item.start ? item.wrong[2] : item.wrong[0]
    assert(!item.needs.includes(other), item.id + ': the wrong link leads to a needed memory')
    assert(reached('wrong', item.kind).includes(other), item.id)
    if (item.kind === 'current') continue
    const missing = trace.linksFor(item, 'missing')
    assert.deepEqual(trace.linksFor(item, 'misleading'), [...missing, item.wrong])
    const cited = trace.linksFor(item, 'cited')
    assert.deepEqual(cited.slice(0, -1), missing)
    const [from, to] = item.drop
    const reverse = ['lock-why', 'order-why'].includes(item.id)
    assert.deepEqual(cited.at(-1), reverse ? [to, 'source', from] : [from, 'source', to], item.id)
  }
  const root = path.resolve(__dirname, '../..')
  for (const {start, needs, optional = []} of project) {
    assert(needs.length > 0, start)
    for (const id of [start, ...needs, ...optional]) execFileSync('git', ['-C', root, 'cat-file', '-e', `${cases.project.revision}:.lorebin/records/${id}/RECORD.md`])
  }
})

test('only the focused trace uses the given question type to choose a direction', () => {
  const {lorebinTrace} = require('./trace.cjs')
  const commands = []
  const read = (...args) => {
    commands.push(args)
    return {matches: [], omitted: 0, superseded_by: ['new']}
  }
  lorebinTrace(read, 'rule', 'why', false)
  lorebinTrace(read, 'rule', 'why', true)
  lorebinTrace(read, 'rule', 'affects', true)
  assert.deepEqual(lorebinTrace(read, 'rule', 'current', true), ['new'])
  const limits = ['--depth', '5', '--limit', '200']
  assert.deepEqual(commands, [
    ['show', 'rule', '--trace', ...limits],
    ['show', 'rule', '--trace', '--follow', 'reasons', ...limits],
    ['show', 'rule', '--trace', '--follow', 'effects', ...limits],
    ['show', 'rule']
  ])
})

test('a trace is exact only without missing or extra memories', () => {
  const {grade: score, followLinks} = require('./trace.cjs')
  const item = {start: 's', needs: ['a', 'b'], optional: ['o']}
  assert.deepEqual(score(item, ['s', 'a', 'b', 'o']), {hits: 2, needed: 2, returned: 2, grade: {complete: true, exact: true}})
  assert.deepEqual(score(item, ['a', 'b', 'x']), {hits: 2, needed: 2, returned: 3, grade: {complete: true, exact: false}})
  assert.deepEqual(score(item, ['a']), {hits: 1, needed: 2, returned: 1, grade: {complete: false, exact: false}})
  const links = [['a', 'b'], ['b', 'a'], ['c', 'a']]
  assert.deepEqual(followLinks(links, 'a', 'why'), ['a', 'b'])
  assert.deepEqual(followLinks(links, 'a', 'affects'), ['a', 'b', 'c'])
})

test('expanded recall can add three distinct text leads without saved links', () => {
  const {expandedIds} = require('./typed.cjs')
  const matches = [{record: {id: 'first'}}]
  const lead = id => ({record: {id}, seed: 'first', terms: ['printer', 'queue']})
  const leads = ['a', 'b', 'c'].map(lead)
  assert.deepEqual(expandedIds({matches, leads}), ['first', 'a', 'b', 'c'])
  assert.throws(() => expandedIds({matches, linked: [lead('a')]}))
  assert.throws(() => expandedIds({matches, leads: [lead('first')]}))
  assert.throws(() => expandedIds({matches, leads: [...leads, lead('d')]}))
  assert.throws(() => expandedIds({matches, leads: [{...lead('a'), seed: 'other'}]}))
})

test('typed projects have valid links and questions', () => withTemp(home => {
  const {projects} = require('./typed.cjs')
  for (const {name, split, records, questions} of projects) {
    assert(['open', 'held'].includes(split), name)
    const keys = new Set(records.map(record => record.key))
    assert.equal(keys.size, records.length, name)
    cases.writeProject(path.join(home, name), records)
    for (const {kind, needs, optional = []} of questions) {
      assert.equal(needs.length === 0, kind === 'none', name)
      for (const key of [...needs, ...optional]) assert(keys.has(key), name + ': ' + key)
      assert(!needs.some(key => optional.includes(key)), name)
    }
  }
}))

test('the report covers every area', () => {
  const {markdown} = require('./report.cjs')
  const row = (area, fields) => ({area, id: area, method: 'lorebin', ...fields})
  const report = markdown({created: '2026-01-01T00:00:00Z', machine: {cpu: 'x', platform: 'y', node: 'z'},
    binaries: {lorebin: {version: 'lorebin 1'}}, cost: [], lost: ['a: first'], rows: [
      row('find', {set: 'project', wording: 'original', split: 'held', grade: {first: true, found: true, complete: false}}),
      row('decide', {kind: 'value', grade: {correct: true}}),
      row('notice', {kind: 'due', grade: {correct: false}}),
      row('check', {kind: 'exception', outcome: 'blocked', grade: {caught: true}}),
      row('trace', {wording: 'given', variant: 'clean', hits: 2, needed: 3, returned: 5, grade: {complete: false, exact: false}}),
      row('trace', {method: 'focused', wording: 'given', variant: 'clean', hits: 3, needed: 3, returned: 4, grade: {complete: true, exact: false}}),
      row('weak', {kind: 'near', split: 'open', grade: {warned: true}}),
      row('weak', {kind: 'near', split: 'held', grade: {warned: false}}),
      row('weak', {kind: 'unanswered', split: 'open', grade: {warned: false}}),
      row('weak', {kind: 'own', split: 'held', grade: {trusted: true}})
    ]})
  assert.match(report, /held-out half \| 0\/1/)
  assert.match(report, /Settled value returned \| 1\/1/)
  assert.match(report, /Check due, reported \| 0\/1/)
  assert.match(report, /Warned on save \| Fix \| Review \| Improve \| Missed/)
  assert.match(report, /Exception with different fields or types \| 1 \| 0 \| 0 \| 0 \| 0 \| 0 \| 1/)
  assert.match(report, /Complete links \| 2\/3 \| 3\/3/)
  assert.match(report, /Complete links \| 2\/5 \| 3\/4/)
  assert.match(report, /own topic, open \| 1\/1/)
  assert.match(report, /own topic, held-out \| 0\/1/)
  assert.match(report, /About Lorebin, open \| 0\/1/)
  assert.match(report, /Held-out \| 1\/1/)
  assert.match(report, /- a: first/)
})
