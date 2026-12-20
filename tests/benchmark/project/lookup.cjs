const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {hash} = require('../../../benchmark/suite.cjs')
const {command} = require('../history/fixture.cjs')
const {tasks} = require('./cases.cjs')
const {read,write,prepare,intact} = require('./fixture.cjs')
const {prompt} = require('./run.cjs')

function questions(key) {
  const {question} = tasks[key]
  const session = prompt('terra',{arm:'git',task:key})
  const paragraphs = session.split('\n\n')
  assert.equal(paragraphs[0],question)
  return {
    recall:question,
    prose:question.replace(/ \([a-z][A-Za-z0-9_]*\)/g,''),
    instructions:'Review the changes. '+question+' Check the existing tests. Return a single JSON object.',
    session:session.replaceAll('\n',' '),
    tools:question+' '+paragraphs[1],
    format:question+' '+paragraphs.at(-1)
  }
}

function capture(project,bin,key) {
  function ids(...args) {
    const {matches} = JSON.parse(command(project,bin,[...args,'--json'])).result
    return matches.map(m=>m.record.id)
  }
  const results = {}
  for (const [kind,query] of Object.entries(questions(key))) results[kind] = ids('recall','--brief',query)
  if (tasks[key].edit) results.review = ids('review','--diff')
  return results
}

function evaluate(base,previous,output) {
  process.umask(0o077)
  const fixture = JSON.parse(read(path.join(base,'fixture.json')))
  const rows = []
  for (const task of Object.keys(tasks)) {
    const dir = fs.mkdtempSync(path.join(path.dirname(base),'lookup-'))
    try {
      const job = {task,arm:'records'}
      const {project,patch} = prepare(base,path.join(dir,task),job)
      const before = capture(project,previous,task)
      const after = capture(project,'./lb',task)
      assert(intact(project,job,patch,fixture))
      rows.push({task,patch,before,after})
    } finally {
      fs.rmSync(dir,{recursive:true,force:true})
    }
  }
  const kinds = new Set(rows.flatMap(row=>Object.keys(row.before)))
  const summary = Object.fromEntries([...kinds].map(kind=>[kind,compare(rows,kind)]))
  const result = {fixture,previous:hash(fs.readFileSync(previous)),summary,rows}
  write(output,JSON.stringify(result,null,2)+'\n')
  return result
}

function compare(rows,kind) {
  const relevant = rows.filter(r=>r.before[kind] && tasks[r.task].sources.length)
  function rank(row,key) {
    const order = row[key][kind]
    const first = order.findIndex(id=>tasks[row.task].sources.includes(id))
    return first===-1 ? Infinity : first+1
  }
  const result = {cases:relevant.length}
  for (const n of [1,3]) {
    const before = relevant.filter(r=>rank(r,'before')<=n)
    const after = relevant.filter(r=>rank(r,'after')<=n)
    result[n] = {before:before.length,after:after.length,
      gains:after.filter(r=>!before.includes(r)).map(r=>r.task),
      losses:before.filter(r=>!after.includes(r)).map(r=>r.task)}
  }
  return result
}

if (require.main===module) {
  const {summary} = evaluate(...process.argv.slice(2).map(p=>path.resolve(p)))
  for (const [kind,result] of Object.entries(summary)) console.log(kind,result)
}
module.exports = {questions,evaluate,compare}
