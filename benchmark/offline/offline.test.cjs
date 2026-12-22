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

test('the report covers every area', () => {
  const {markdown} = require('./report.cjs')
  const row = (area, fields) => ({area, id: area, method: 'lorebin', ...fields})
  const report = markdown({created: '2026-01-01T00:00:00Z', machine: {cpu: 'x', platform: 'y', node: 'z'},
    binaries: {lorebin: {version: 'lorebin 1'}}, cost: [], lost: ['a: first'], rows: [
      row('find', {set: 'project', wording: 'original', split: 'held', grade: {first: true, found: true, complete: false}}),
      row('decide', {kind: 'value', grade: {correct: true}}),
      row('notice', {kind: 'due', grade: {correct: false}}),
      row('check', {kind: 'exception', outcome: 'blocked', grade: {caught: true}})
    ]})
  assert.match(report, /held-out half \| 0\/1/)
  assert.match(report, /Settled value returned \| 1\/1/)
  assert.match(report, /Check due, reported \| 0\/1/)
  assert.match(report, /Exception with different fields or types \| 1 \| 0 \| 0 \| 0 \| 0 \| 1/)
  assert.match(report, /- a: first/)
})
