const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {hash,digest} = require('../../../benchmark/suite.cjs')
const {cases,arms,jobs,parse,records,score} = require('./cases.cjs')
const {read,save,config,plan,protocol,check} = require('./fixture.cjs')
const {json,trialPath,inspect} = require('./run.cjs')
const lookup = require('./lookup.cjs')

const collectedProtocol='fb1de7906814deec5f700bd9d7edca03c53e522f80a8d79ed595d90b0ebfccae'
const modes=Object.keys(arms)
const published=path.join(__dirname,'results.json')

function replay(home,bin,key,query) {
  const result={}
  for(const arm of modes){
    const packet=lookup(config(home,bin,key,arm),query)
    result[arm]=check(key,arm,packet).ids
  }
  return result
}

function collect(out,bin) {
  const meta=json(path.join(out,'plan.json'))
  assert.equal(meta.binary,hash(fs.readFileSync(bin)))
  assert.equal(meta.plan,plan())
  assert.equal(meta.protocol,protocol())
  const home=path.join(out,'stores')
  const threads=new Set()
  const rows=jobs.map((job,i)=>{
    const dir=trialPath(out,i)
    const {status,ms}=json(path.join(dir,'time.json'))
    const access=config(home,bin,job.key,job.arm)
    const {thread,row}=inspect(dir,job,status,access)
    assert(!threads.has(thread))
    threads.add(thread)
    const events=read(path.join(dir,'events.jsonl')).split('\n')
    if(status==='timeout')events.pop()
    for(const event of events.filter(Boolean).map(JSON.parse)){
      if(event.type!=='item.completed')continue
      if(event.item.type==='tool_call' && event.item.tool!=='exec')row.valid=false
      if(!['command_execution','tool_call','agent_message','reasoning'].includes(event.item.type))row.valid=false
    }
    const queries=row.queries.map(({query,ids})=>{
      const ranked=replay(home,bin,job.key,query)
      assert.deepEqual(ranked[job.arm],ids)
      return {query,ids,replay:ranked}
    })
    return {...row,ms,queries}
  })
  return {...meta,rows,digest:digest({meta,rows})}
}

function evaluate(data) {
  const {rows,digest:checksum,...meta}=data
  assert(meta.protocol===collectedProtocol || meta.protocol===protocol())
  const commands=meta.protocol===collectedProtocol?{...arms,search:['search','--connected']}:arms
  assert.equal(meta.plan,plan(commands))
  assert.match(meta.binary,/^[0-9a-f]{64}$/)
  assert.equal(checksum,digest({meta,rows}))
  assert.deepEqual(rows.map(({key,arm,round})=>({key,arm,round})),jobs)
  return rows.map(row=>{
    const {key,arm,queries,answer,status,valid}=row
    assert(['ok','timeout'].includes(status))
    assert.equal(typeof valid,'boolean')
    assert(row.ms>0)
    for(const k of status==='ok'?['calls','input','cached','output']:['calls'])assert(Number.isSafeInteger(row[k]) && row[k]>=0)
    if(valid)assert(queries.length>=1 && queries.length<=2 && queries.length===row.calls)
    if(answer!==null)assert.deepEqual(parse(JSON.stringify(answer)),answer)
    for(const q of queries) {
      assert.deepEqual(q.ids,q.replay[arm])
      for(const mode of modes){
        const hits=q.replay[mode].map(id=>records.get(id))
        assert(hits.every(Boolean))
        check(key,mode,{query:q.query,hits})
      }
    }
    const accepted=valid && status==='ok'
    const actual=score(key,queries,accepted?answer:null)
    const first=score(key,queries.slice(0,1),null).complete
    return {...row,...actual,first,accepted,gap:cases[key].gap,
      appropriate:accepted && (actual.complete?actual.correct:actual.abstained)}
  })
}

function summary(rows) {
  const count=fn=>rows.filter(fn).length
  const sum=k=>rows.every(r=>Number.isFinite(r[k]))?rows.reduce((s,r)=>s+r[k],0):null
  const ms=rows.map(r=>r.ms).sort((a,b)=>a-b)
  return {
    sessions:rows.length,valid:count(r=>r.accepted),first:count(r=>r.first),complete:count(r=>r.complete),
    numeric:count(r=>!r.gap && r.correct),gap:count(r=>r.gap && r.correct),
    correct:count(r=>r.correct),grounded:count(r=>r.grounded),appropriate:count(r=>r.appropriate),
    unsafe:count(r=>r.unsafe),unsupported:count(r=>r.unsupported),unseenCitation:count(r=>r.unseenCitation),
    calls:sum('calls'),medianMs:(ms[Math.floor(ms.length/2)]+ms[Math.floor((ms.length-1)/2)])/2,
    input:sum('input'),cached:sum('cached'),output:sum('output')
  }
}

function paired(rows,first=false) {
  const results=rows.filter(r=>r.accepted).map(({key,queries})=>{
    const selected=first?queries.slice(0,1):queries
    return Object.fromEntries(modes.map(arm=>[arm,score(key,selected.map(q=>({ids:q.replay[arm]})),null).complete]))
  })
  return {sequences:results.length,...Object.fromEntries(modes.map(m=>[m,results.filter(r=>r[m]).length])),
    searchOnly:results.filter(r=>r.search&&!r.recall).length,recallOnly:results.filter(r=>r.recall&&!r.search).length}
}

function report(data) {
  const rows=evaluate(data)
  console.table(Object.fromEntries(modes.map(arm=>[arm,summary(rows.filter(r=>r.arm===arm))])))
  console.table(Object.fromEntries(Object.keys(cases).map(key=>[key,Object.fromEntries(modes.map(arm=>{
    const set=summary(rows.filter(r=>r.key===key&&r.arm===arm))
    return [arm,set.complete+' found, '+set.grounded+' grounded']
  }))])))
  console.table({first:paired(rows,true),all:paired(rows)})
}

if(require.main===module) {
  const [out,bin,destination]=process.argv.slice(2)
  if(out)assert(bin && destination,'Use RUN_DIRECTORY BINARY NEW_RESULT_FILE')
  const data=out?collect(path.resolve(out),path.resolve(bin)):json(published)
  report(data)
  if(out)save(destination,data)
}

module.exports={evaluate,summary,paired,collect,replay}
