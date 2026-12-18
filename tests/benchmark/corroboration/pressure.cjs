const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {hash} = require('../../../benchmark/suite.cjs')
const {fixture} = require('./cases.cjs')
const {setup} = require('./run.cjs')

function prepare(root,bin,count) {
  const f=fixture('lateCopies')
  while(f.reports.length<count){
    const first=f.reports[0]
    const id=String(f.reports.length+1).padStart(12,'0')
    f.reports.push({...first,record:{...first.record,id}})
  }
  const {run}=setup(root,bin,f)
  const samples=[]
  let observed
  function measure(warmup) {
    const start=performance.now()
    const output=run('local','recall','--connected','quartz','--limit','3','--max-bytes','2400','--json')
    const ms=performance.now()-start
    const {matches,coverage,omitted}=JSON.parse(output).result
    assert.equal(matches.length,3)
    assert.equal(matches[0].role,'local')
    assert.deepEqual(coverage.skipped,[])
    assert.equal(coverage.byte_limit_reached,false)
    assert.equal(omitted,count-2)
    const ids=matches.slice(1).map(m=>Number(m.record.id))
    const runs=new Set(ids.map(id=>f.reports[id-1].event)).size
    const result={ids,runs,deferred:coverage.deferred}
    if(observed)assert.deepEqual(result,observed)
    observed=result
    if(!warmup)samples.push(ms)
  }
  function result() {
    samples.sort((a,b)=>a-b)
    const pct=p=>Number(samples[Math.ceil(samples.length*p)-1].toFixed(3))
    function position(query,limit) {
      const {matches}=JSON.parse(run('local','recall','--connected',query,'--limit',String(limit),'--max-bytes','2400','--json')).result
      return matches.findIndex(m=>m.record.id===f.reports[1].record.id)+1 || null
    }
    const specific=position('quartz replay',3)
    const expanded=position('quartz',count+1)
    return {binary:hash(fs.readFileSync(bin)),reports:count,...observed,specific,expanded,n:samples.length,p50:pct(.50),p95:pct(.95)}
  }
  return {measure,result}
}

const paths=process.argv.slice(2)
if(!paths.length)paths.push('zig-out/bin/lorebin')
const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-pressure-'))
try {
  const cases=paths.flatMap((bin,i)=>[7,1000].map(count=>prepare(path.join(root,i+'-'+count),path.resolve(bin),count)))
  for(let round=0;round<105;round++){
    for(let i=0;i<cases.length;i++)cases[(i+round)%cases.length].measure(round<5)
  }
  console.log(JSON.stringify(cases.map(c=>c.result()),null,2))
} finally {
  fs.rmSync(root,{recursive:true,force:true})
}
