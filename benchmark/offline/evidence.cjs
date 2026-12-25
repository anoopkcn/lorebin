const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {archiveProject} = require('./cases.cjs')
const {bm25} = require('./methods.cjs')
const {withTemp} = require('./run.cjs')
const {session} = require('./structured.cjs')
const {grade, lorebinTrace, writeVariant} = require('./trace.cjs')

const revision = '6049d4220e8ca89ac0630edda14c1299751247ab'
const variants = ['clean', 'missing', 'wrong', 'misleading']
const extraLimit = 3

function answer(read, item, search) {
  const {id, variant, kind, question, start} = item
  const [first] = read('recall', '--local', '--limit', '1', question).matches
  return [['given', start], ['question', first?.record.id ?? null]].flatMap(([wording, selected]) => {
    const trace = selected ? lorebinTrace(read, selected, kind, true) : []
    const score = (extra, fields) => {
      const result = grade(item, selected ? [selected, ...trace, ...extra] : [])
      return {id, variant, kind, wording, start, selected, trace, ...fields, ...result, unrelated: result.returned - result.hits}
    }
    if (!search) return score([])
    const limit = trace.length + extraLimit
    const raw = selected ? search.ids(question, limit).filter(id => !trace.includes(id)).slice(0, extraLimit) : []
    const {matches, leads} = selected
      ? read('show', selected, '--trace', '--follow', kind === 'why' ? 'reasons' : 'effects',
        '--depth', '5', '--limit', String(limit), '--leads', question)
      : {matches: [], leads: []}
    assert.deepEqual(matches.map(match => match.record.id), trace)
    const ids = leads.map(lead => lead.record.id)
    assert.equal(new Set([...trace, ...ids]).size, trace.length + ids.length)
    assert(ids.length <= extraLimit && leads.every(lead => trace.includes(lead.seed) && lead.terms.length >= 2))
    return [
      score([], {method: 'trace'}),
      score(raw, {method: 'raw', extra: raw}),
      score(ids, {method: 'leads', extra: ids})
    ]
  })
}

function evaluate(binary, {records, questions, project}, compare) {
  const rows = questions.flatMap(question => variants.flatMap(variant => withTemp(home => {
    const dir = path.join(home, 'controlled')
    const item = writeVariant(dir, records, question, variant)
    return answer(session(binary, dir, home).read, item, compare && bm25(dir))
  })))
  return rows.concat(withTemp(home => {
    const dir = path.join(home, 'project')
    archiveProject(dir, revision)
    const {read} = session(binary, dir, home)
    const search = compare && bm25(dir)
    return project.flatMap(item => answer(read, {...item, variant: 'project'}, search))
  }))
}

function summarize(rows) {
  return Object.values(Object.groupBy(rows, row => row.variant + '/' + row.wording + '/' + row.method)).map(group => {
    const {variant, wording, method} = group[0]
    return {variant, wording, ...(method && {method}), questions: group.length,
      complete: group.filter(row => row.grade.complete).length,
      exact: group.filter(row => row.grade.exact).length,
      unrelated: group.reduce((sum, row) => sum + row.unrelated, 0)}
  })
}

function main() {
  const {values} = parseArgs({options: {
    lorebin: {type: 'string', default: path.resolve(__dirname, '../../zig-out/bin/lorebin')},
    leads: {type: 'boolean'}, held: {type: 'boolean'}, out: {type: 'string'}
  }})
  const split = values.held ? 'held' : 'open'
  const cases = require('../cases/evidence/' + split + '.json')
  const binary = fs.realpathSync(values.lorebin)
  const version = execFileSync(binary, ['--version'], {encoding: 'utf8'}).trim()
  const rows = evaluate(binary, cases, values.leads)
  const summary = summarize(rows)
  console.log(version, split, revision)
  console.table(summary)
  if (values.out) {
    const hash = data => createHash('sha256').update(data).digest('hex')
    const result = {version, binary: hash(fs.readFileSync(binary)), split, cases: hash(JSON.stringify(cases)), revision, summary, rows}
    fs.writeFileSync(values.out, JSON.stringify(result, null, 1) + '\n')
  }
}

if (require.main === module) main()
module.exports = {revision, variants, answer, summarize}
