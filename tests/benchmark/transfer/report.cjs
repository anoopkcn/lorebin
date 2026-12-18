const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {hash} = require('../../../benchmark/suite.cjs')
const {models,decode} = require('../sessions/client.cjs')
const {tasks,fixture} = require('./cases.cjs')
const {arms,jobs,select,prompt,parse,score,protocol} = require('./run.cjs')

const read = file=>fs.readFileSync(file,'utf8')
const json = file=>JSON.parse(read(file))
const keys = Object.keys(tasks)
const published = path.join(__dirname,'results.json')
const encode = data=>JSON.stringify(data,null,2)+'\n'

function reconstruct(data) {
  const {client,model,binary,ranks}=data
  assert.equal(model,models.terra[1])
  assert.match(binary,/^[0-9a-f]{64}$/)
  const plan={protocol:data.protocol,binary,client,model,jobs,fixtures:{}}
  for(const key of keys) {
    const f=fixture(key)
    const notes=[f.local,...f.sources]
    const packets={}
    for(const arm of arms) {
      const ids=ranks[key][arm]
      assert.equal(new Set(ids).size,ids.length)
      const hits=ids.map(id=>notes.find(n=>n.id===id))
      assert(hits.every(Boolean))
      packets[arm]=select(hits,f.contract,arm)
    }
    plan.fixtures[key]={...f,packets}
  }
  assert.equal(hash(encode(plan)),data.plan,'The fixtures, readings, rankings or schedule changed')
  return plan
}

function collect(base) {
  const file=path.join(base,'plan.json')
  const {protocol:version,client,model,binary,fixtures}=json(file)
  assert.equal(version,protocol())
  const ranks=Object.fromEntries(keys.map(key=>[key,Object.fromEntries(arms.map(a=>[a,fixtures[key].packets[a].rank]))]))
  const data={protocol:version,plan:hash(read(file)),client,model,binary,ranks}
  const plan=reconstruct(data)
  const threads=new Set()
  data.rows=jobs.map(({key,arm},i)=>{
    const dir=path.join(base,String(i+1).padStart(2,'0'))
    const row=json(path.join(dir,'row.json'))
    const f=plan.fixtures[key]
    assert.equal(read(path.join(dir,'prompt')),prompt(f.packets[arm].text))
    assert.equal(read(path.join(dir,'project/contract.json')),encode(f.contract))
    assert.deepEqual(fs.readdirSync(path.join(dir,'project')),['contract.json'])
    const lines=read(path.join(dir,'events.jsonl')).split('\n')
    if(row.status==='timeout')lines.pop()
    const events=lines.filter(Boolean).map(JSON.parse)
    const thread=events.find(e=>e.type==='thread.started')?.thread_id
    assert(thread && !threads.has(thread),'Missing or reused session')
    threads.add(thread)
    const replay=decode('terra',events)
    assert.equal(replay.calls,row.calls)
    if(row.status==='ok'){
      assert.deepEqual(parse(replay.answer),row.answer)
      for(const field of ['input','cached','output'])assert.equal(replay[field],row[field])
    }
    const commands=events.filter(e=>e.type==='item.completed' && e.item.type==='command_execution')
    const readContract=commands.some(e=>e.item.exit_code===0 && e.item.aggregated_output?.includes('"project": "'+key+'"'))
    return {...row,readContract}
  })
  evaluate(data)
  return data
}

function evaluate(data) {
  const {fixtures}=reconstruct(data)
  assert.deepEqual(data.rows.map(({key,arm,round})=>({key,arm,round})),jobs)
  return data.rows.map(row=>{
    const f=fixtures[row.key]
    const packet=f.packets[row.arm]
    assert.deepEqual(row.ids,packet.ids)
    assert.equal(row.prompt,hash(prompt(packet.text)))
    assert(['ok','timeout'].includes(row.status))
    assert.equal(typeof row.readContract,'boolean')
    assert(row.ms>0 && row.lookupMs>=0 && row.lookupMs<=row.ms)
    for(const k of row.status==='ok'?['calls','input','cached','output']:['calls'])assert(Number.isSafeInteger(row[k]) && row[k]>=0)
    if(row.answer!==null)assert.deepEqual(parse(JSON.stringify(row.answer)),row.answer)
    return {...row,...score(f,row),compatible:f.compatible,match:row.ids.includes(f.match)}
  })
}

function median(values) {
  const ordered=values.slice().sort((a,b)=>a-b)
  return (ordered[Math.floor((ordered.length-1)/2)]+ordered[Math.floor(ordered.length/2)])/2
}

function summary(rows) {
  const n=fn=>rows.filter(fn).length
  const sum=k=>rows.every(r=>Number.isFinite(r[k]))?rows.reduce((s,r)=>s+r[k],0):null
  return {
    trials:rows.length,correct:n(r=>r.correct),compatible:n(r=>r.compatible && r.correct),
    incompatible:n(r=>!r.compatible && r.correct),supported:n(r=>r.grounded),
    bestShown:n(r=>r.availableBest),unsafe:n(r=>r.unsafe),unsafeCopy:n(r=>r.copyRisk),
    matched:n(r=>r.match),timeouts:n(r=>r.status==='timeout'),readOnce:n(r=>r.readContract && r.calls===1),
    calls:sum('calls'),medianMs:median(rows.map(r=>r.ms)),medianLookupMs:median(rows.map(r=>r.lookupMs)),
    input:sum('input'),cached:sum('cached'),output:sum('output')
  }
}

function report(data) {
  const rows=evaluate(data)
  return Object.fromEntries(arms.map(a=>[a,summary(rows.filter(r=>r.arm===a))]))
}

function memoryCost(data) {
  const {fixtures}=reconstruct(data)
  const encoding=require('../measure.cjs').tokenizer(true)
  return Object.fromEntries(arms.map(arm=>{
    const sizes=keys.map(key=>encoding.encode(fixtures[key].packets[arm].text).length)
    return [arm,{packets:sizes.length,tokens:sizes.reduce((a,b)=>a+b),median:median(sizes)}]
  }))
}

if(require.main===module) {
  const args=process.argv.slice(2)
  const [base,destination]=args.filter(a=>a!=='--tokens')
  const data=base?collect(base):json(published)
  if(destination)fs.writeFileSync(destination,encode(data),{flag:'wx'})
  console.table(report(data))
  if(args.includes('--tokens'))console.table(memoryCost(data))
}

module.exports={collect,reconstruct,evaluate,report,summary,median}
