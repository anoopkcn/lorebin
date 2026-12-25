const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {archiveProject} = require('./cases.cjs')
const {withTemp} = require('./run.cjs')
const {session} = require('./structured.cjs')
const {grade, lorebinTrace, writeVariant} = require('./trace.cjs')

const revision = '6049d4220e8ca89ac0630edda14c1299751247ab'
const variants = ['clean', 'missing', 'wrong', 'misleading']

function answer(read, item) {
  const {id, variant, kind, question, start} = item
  const [first] = read('recall', '--local', '--limit', '1', question).matches
  return [['given', start], ['question', first?.record.id ?? null]].map(([wording, selected]) => {
    const trace = selected ? lorebinTrace(read, selected, kind, true) : []
    const score = grade(item, selected ? [selected, ...trace] : [])
    return {id, variant, kind, wording, start, selected, trace, ...score, unrelated: score.returned - score.hits}
  })
}

function evaluate(binary, {records, questions, project}) {
  const rows = questions.flatMap(question => variants.flatMap(variant => withTemp(home => {
    const dir = path.join(home, 'controlled')
    const item = writeVariant(dir, records, question, variant)
    return answer(session(binary, dir, home).read, item)
  })))
  return rows.concat(withTemp(home => {
    const dir = path.join(home, 'project')
    archiveProject(dir, revision)
    const {read} = session(binary, dir, home)
    return project.flatMap(item => answer(read, {...item, variant: 'project'}))
  }))
}

function summarize(rows) {
  return Object.values(Object.groupBy(rows, row => row.variant + '/' + row.wording)).map(group => {
    const {variant, wording} = group[0]
    return {variant, wording, questions: group.length,
      complete: group.filter(row => row.grade.complete).length,
      exact: group.filter(row => row.grade.exact).length,
      unrelated: group.reduce((sum, row) => sum + row.unrelated, 0)}
  })
}

function main() {
  const {values} = parseArgs({options: {
    lorebin: {type: 'string', default: path.resolve(__dirname, '../../zig-out/bin/lorebin')},
    held: {type: 'boolean'}, out: {type: 'string'}
  }})
  const split = values.held ? 'held' : 'open'
  const cases = require('../cases/evidence/' + split + '.json')
  const binary = fs.realpathSync(values.lorebin)
  const version = execFileSync(binary, ['--version'], {encoding: 'utf8'}).trim()
  const rows = evaluate(binary, cases)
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
