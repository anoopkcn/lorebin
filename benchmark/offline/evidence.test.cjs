const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {test} = require('node:test')
const {archiveProject} = require('./cases.cjs')
const {revision, variants, answer, summarize} = require('./evidence.cjs')
const {withTemp} = require('./run.cjs')
const {linksFor} = require('./trace.cjs')
const open = require('../cases/evidence/open.json')
const held = require('../cases/evidence/held.json')

test('each split has distinct questions and valid evidence in both directions', () => withTemp(home => {
  archiveProject(home, revision)
  const pinned = new Set(fs.readdirSync(path.join(home, '.lorebin/records')))
  const ids = new Set()
  const texts = new Set()
  for (const {project, questions, records} of [open, held]) {
    const keys = new Set(records.map(record => record.key))
    assert.equal(keys.size, records.length)
    for (const [items, valid] of [[project, pinned], [questions, keys]]) {
      assert.deepEqual(new Set(items.map(item => item.kind)), new Set(['why', 'affects']))
      for (const {id, question, start, needs, optional = []} of items) {
        assert(!ids.has(id) && !texts.has(question), id)
        ids.add(id)
        texts.add(question)
        const all = [start, ...needs, ...optional]
        assert(needs.length > 0 && new Set(all).size === all.length, id)
        assert(all.every(key => valid.has(key)), id)
      }
    }
    for (const item of questions) {
      const links = variant => linksFor(item, variant, records)
      const clean = links('clean')
      const missing = links('missing')
      assert.equal(clean.length, missing.length + 1, item.id)
      assert.deepEqual(links('wrong'), [...clean, item.wrong])
      assert.deepEqual(links('misleading'), [...missing, item.wrong])
      const [from, verb, to] = item.wrong
      const [branch, distractor] = item.kind === 'why' ? [from, to] : [to, from]
      assert.equal(verb, 'source')
      assert(item.drop.includes(branch) && keys.has(distractor))
      assert(![item.start, ...item.needs, ...(item.optional ?? [])].includes(distractor))
    }
  }
}))

test('the first search hit can supply evidence even with no neighbors', () => {
  const item = {id: 'limit', kind: 'why', variant: 'missing', start: 'rule', needs: ['trial']}
  const matches = ids => ({matches: ids.map(id => ({record: {id}})), omitted: 0})
  const read = (command, id) => command === 'recall' ? matches(['trial']) : matches([id])
  const [given, question] = answer(read, item)
  assert.equal(given.returned, 0)
  assert.equal(given.grade.complete, false)
  assert.equal(question.selected, 'trial')
  assert.equal(question.returned, 1)
  assert.equal(question.grade.exact, true)
  const [, empty] = answer(command => matches(command === 'recall' ? [] : ['trial']), item)
  assert.equal(empty.selected, null)
  assert.equal(empty.grade.complete, false)
})

test('text comparisons give both methods the same space beyond the saved links', () => {
  const item = {kind: 'why', variant: 'missing', start: 'rule', question: 'Why?', needs: ['fact', 'trial']}
  const matches = ['rule', 'fact'].map(id => ({record: {id}}))
  const read = (command, ...args) => {
    if (command === 'recall') return {matches: []}
    if (!args.includes('--leads')) return {matches, omitted: 0}
    assert.equal(args[args.indexOf('--limit') + 1], '5')
    return {matches, leads: [{record: {id: 'trial'}, seed: 'fact', terms: ['amber', 'valves']}]}
  }
  const search = {ids(question, limit) {
    assert.equal(limit, 5)
    return ['unused', 'rule', 'fact', 'trial', 'other']
  }}
  const [trace, raw, leads, ...empty] = answer(read, item, search)
  assert.deepEqual(raw.extra, ['unused', 'trial', 'other'])
  assert.deepEqual(leads.extra, ['trial'])
  assert.deepEqual([trace, raw, leads].map(row => [row.method, row.grade.complete, row.unrelated]), [
    ['trace', false, 0], ['raw', true, 2], ['leads', true, 0]
  ])
  assert.equal(empty.length, 3)
  assert(empty.every(row => row.selected === null && row.returned === 0))
})

test('missing evidence and unrelated results have different costs', () => {
  const item = {kind: 'affects', variant: 'clean', start: 'rule', needs: ['a', 'b'], optional: ['o']}
  const score = ids => answer(() => ({matches: ids.map(id => ({record: {id}})), omitted: 0}), item)[0]
  const rows = [score(['rule', 'a']), score(['a', 'b', 'x']), score(['rule', 'a', 'b', 'o'])]
  assert.deepEqual(rows.map(row => [row.grade.complete, row.grade.exact, row.unrelated]), [
    [false, false, 0], [true, false, 1], [true, true, 0]
  ])
  assert.deepEqual(summarize(rows), [
    {variant: 'clean', wording: 'given', questions: 3, complete: 2, exact: 1, unrelated: 1}
  ])
})

test('the default run scores only open questions with both starts', () => withTemp(home => {
  const out = path.join(home, 'results.json')
  const bin = process.env.LOREBIN_BIN || path.resolve(__dirname, '../../zig-out/bin/lorebin')
  execFileSync(process.execPath, [path.join(__dirname, 'evidence.cjs'), '--lorebin', bin, '--out', out])
  const {split, rows} = JSON.parse(fs.readFileSync(out, 'utf8'))
  assert.equal(split, 'open')
  for (const wording of ['given', 'question']) {
    for (const variant of [...variants, 'project']) {
      const expected = variant === 'project' ? open.project : open.questions
      const actual = rows.filter(row => row.variant === variant && row.wording === wording)
      assert.deepEqual(actual.map(row => row.id), expected.map(item => item.id))
    }
  }
  assert.equal(rows.length, 2 * (open.project.length + variants.length * open.questions.length))
}))
