const assert = require('node:assert/strict')
const fs = require('node:fs')
const {digest} = require('../../../benchmark/suite.cjs')
const {names,fixture,groupByContent,groupByReceipt,audit} = require('./cases.cjs')
const {files,validate} = require('./run.cjs')

function compare(before,after) {
  validate(before.rows)
  validate(after.rows)
  const rows=before.rows.map(({name,corpus,ids},i)=>({name,corpus,before:ids,after:after.rows[i].ids}))
  const data={format:2,before:before.binary,after:after.binary,rows}
  return {...data,digest:digest(data)}
}

function archivedCorpus(f) {
  return files(f).map(([project,id,text])=>[project,id,text
    .replace('- TYPE: note','- TYPE: observation')
    .replace('- TYPE: task','- TYPE: work')
    .replace('- TYPE: fact','- TYPE: constraint')
    .replace('- CONTEXT: ','- WHEN: ')
    .replace('- DATA: {"accepted":8}\n\nCompare','- VALUE: Require eight accepted rows.\n\nCompare')
    .replace(/- DATA: {"accepted":(\d+)}/,'- METRIC: accepted=$1')])
}

function evaluate(result) {
  const {digest:checksum,...data}=result
  assert.equal(checksum,digest(data))
  for(const id of [data.before,data.after])assert.match(id,/^[a-f0-9]{64}$/)
  assert.deepEqual(data.rows.map(row=>row.name),names)
  return data.rows.map(row=>{
    const f=fixture(row.name)
    assert.equal(digest(data.format===2?files(f):archivedCorpus(f)),row.corpus)
    function inspect(ids) {
      assert.equal(new Set(ids).size,ids.length)
      assert(ids.every(id=>Number.isSafeInteger(id) && id>=1 && id<=f.reports.length))
      const selected=ids.map(id=>f.reports[id-1])
      const limited=selected.slice(0,2).filter(r=>r.record.release!=='r2')
      return {...audit(f,selected),currentRuns:new Set(limited.map(r=>r.event)).size}
    }
    const groups=groupByReceipt(f.reports)
    return {name:row.name,runs:f.events.length,reports:f.reports.length,
      before:inspect(row.before),after:inspect(row.after),content:audit(f,groupByContent(f.reports)),
      receipt:audit(f,groups.visible),identified:groups.confirmed,unknown:groups.unknown,conflict:groups.conflict}
  })
}

function totals(rows) {
  const sum=fn=>rows.reduce((n,r)=>n+fn(r),0)
  return ['before','content','after','receipt'].map(method=>{
    const shown=sum(r=>r[method].shown),repeated=sum(r=>r[method].repeated)
    return {method,shown,distinct:shown-repeated,lost:sum(r=>r[method].lost),repeated}
  })
}

if(require.main===module) {
  const [before,after,destination]=process.argv.slice(2)
  const load=file=>JSON.parse(fs.readFileSync(file,'utf8'))
  const data=before?compare(load(before),load(after)):require('./results.json')
  const rows=evaluate(data)
  console.table(rows.map(r=>({name:r.name,runs:r.runs,reports:r.reports,before:r.before.shown,after:r.after.shown,
    lostBefore:r.before.lost,lostAfter:r.after.lost,lostByContent:r.content.lost,identified:r.identified,
    unknown:r.unknown,conflict:r.conflict,limitedBefore:r.before.currentRuns,limitedAfter:r.after.currentRuns})))
  console.table(totals(rows))
  if(destination)fs.writeFileSync(destination,JSON.stringify(data,null,2)+'\n',{flag:'wx'})
}
module.exports={compare,evaluate,totals}
