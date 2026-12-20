const fs=require('node:fs')
const path=require('node:path')
const assert=require('node:assert/strict')
const {hash,digest}=require('../../../benchmark/suite.cjs')
const {models}=require('../sessions/client.cjs')
const {guides,jobs,key,protocol,seconds}=require('./run.cjs')
const {tasks,prompt}=require('./cases.cjs')
const {restriction}=require('./restrict.cjs')
const {grade,actionName}=require('./score.cjs')
const collectedProtocol='0703ff13ecddfded9da58a38ea3995ff5a8254d5139e3f46c3d5fac1fa5a7037'
const collectedScoring='6c68c7112e01534d14de7374cbc0ab8cab54e9798cc8e2055b8ec8748a0c9c7e'
const groups={terra:'terra',sonnet:'sonnet',explicit:'sonnet'}
const names=['current','proposed']
const read=p=>fs.readFileSync(p,'utf8')
const json=p=>JSON.parse(read(p))
const savedResults=path.join(__dirname,'results.json')
const scoring=()=>hash(read(path.join(__dirname,'score.cjs')))
const failedChecks=checks=>Object.keys(checks).filter(k=>!checks[k])

function operation({args,code,blocked}){
  const name=actionName(args)
  const label=/^[-a-z]+$/.test(name)?name:'?'
  return label+(args.includes('--help')?' help':'')+(blocked?' blocked':code?' exit='+code:'')
}

function keyedWrites(task,trace){
  if(!['finish','release'].includes(task))return
  const keys=trace.filter(({args,code})=>code===0&&['report',task].includes(actionName(args))&&!args.includes('--help'))
    .map(({args})=>args.includes('--request-id')?args[args.indexOf('--request-id')+1]:args.find(a=>a.startsWith('--request-id='))?.slice(13))
  return keys.length===2&&keys.every(Boolean)&&keys[0]!==keys[1]
}

function collect(first,repeat){
  const encoder=require('../measure.cjs').tokenizer(true)
  const skill=guides(),inputs={},clients={},rows=[]
  let binary
  for(const name of names){
    const text=skill[name]
    inputs[name]={hash:hash(text),bytes:Buffer.byteLength(text),tokens:encoder.encode(text).length}
  }
  for(const [group,model] of Object.entries(groups)){
    const dir=group==='explicit'?repeat:first
    const prefix=group==='explicit'?restriction:''
    for(const lane of [0,1]){
      const m=json(path.join(dir,model+'-'+lane+'.json'))
      binary??=m.binary
      clients[model]??=m.client
      assert.deepEqual(m,{name:model,lane,model:models[model][1],effort:'medium',seconds,protocol:protocol(),binary,
        client:clients[model],guides:Object.fromEntries(names.map(n=>[n,hash(prefix+skill[n])]))})
      for(const job of jobs(model,lane)){
        const folder=path.join(dir,key(job))
        const result=json(path.join(folder,'result.json'))
        const before=json(path.join(folder,'before.json'))
        const question=prompt(job,prefix+skill[job.guide])
        assert.equal(read(path.join(folder,'prompt')),question)
        assert.equal(result.prompt,hash(question))
        for(const [k,v] of Object.entries(job))assert.equal(result[k],v)
        assert.deepEqual(result.trace,read(path.join(folder,'project','trace')).split('\n').filter(Boolean).map(JSON.parse))
        const {status,ms,calls,denied,usage,trace}=result
        const score=grade(result,before)
        rows.push({group,...job,status,ms,calls,denied,usage,operations:trace.map(operation),failed:failedChecks(score.checks),
          followUp:score.followUp,keyed:keyedWrites(job.task,trace),actual:score.actual,expected:score.expected})
      }
    }
  }
  return {protocol:protocol(),scoring:scoring(),restriction:hash(restriction),binary,clients,inputs,rows,digest:digest(rows)}
}

function validate(data){
  assert(data.protocol===collectedProtocol || data.protocol===protocol())
  assert.equal(data.scoring,data.protocol===collectedProtocol?collectedScoring:scoring())
  assert.equal(data.restriction,hash(restriction))
  const {rows}=data
  assert.equal(data.digest,digest(rows))
  const expected=Object.entries(groups).flatMap(([group,model])=>
    [0,1].flatMap(lane=>jobs(model,lane).map(job=>group+'/'+key(job))))
  assert.deepEqual(rows.map(r=>r.group+'/'+key(r)),expected)
  for(const row of rows){
    assert(['ok','timeout','turn_limit'].includes(row.status))
    assert(row.ms>0&&row.calls>=0&&row.denied>=0)
    if(row.status==='ok')assert(row.usage.input>=row.usage.cached&&row.usage.output>0)
    assert.equal(!!row.expected,!!tasks[row.task].keys)
    if(row.expected){
      assert.deepEqual(Object.keys(row.expected),tasks[row.task].keys)
      const fixture={expected:row.expected}
      const {checks}=grade({status:row.status,answer:JSON.stringify(row.actual)},{fixture})
      assert.deepEqual(failedChecks(checks),row.failed.filter(k=>k!=='unchanged'))
    }
    if(row.status!=='ok')assert(row.failed.includes('completed'))
  }
  return data
}

function semantic(row){
  if(!row.failed.length)return true
  if(row.task!=='replay'||!row.failed.every(k=>k==='oldAttempt'||k==='currentOwner'))return false
  const {oldAttempt,currentOwner}=row.actual
  return (oldAttempt?.id??oldAttempt)===row.expected.oldAttempt&&
    (currentOwner?.actor??currentOwner)===row.expected.currentOwner
}

function median(values){
  if(!values.length)return null
  const a=values.toSorted((x,y)=>x-y)
  return (a[Math.floor((a.length-1)/2)]+a[Math.floor(a.length/2)])/2
}
const strict=r=>!r.failed.length
function summarize(rows){
  const table={}
  const pairs={}
  for(const group of Object.keys(groups)){
    const selected=rows.filter(r=>r.group===group)
    const [current,proposed]=names.map(n=>selected.filter(r=>r.guide===n))
    for(const runs of [current,proposed]){
      const ok=runs.filter(strict)
      const operations=runs.flatMap(r=>r.operations)
      const usage=field=>runs.every(r=>Number.isFinite(r.usage[field]))
        ?runs.reduce((sum,r)=>sum+r.usage[field],0):null
      table[group+' '+runs[0].guide]={
        pass:ok.length,read:ok.filter(r=>r.expected).length,write:ok.filter(r=>!r.expected).length,
        semantic:runs.filter(semantic).length,denied:runs.filter(r=>r.denied).length,
        followUp:runs.filter(r=>r.followUp).length,keyed:runs.filter(r=>r.keyed).length,
        cli:operations.length,exit2:operations.filter(op=>op.endsWith(' exit=2')).length,
        medianMs:median(runs.map(r=>r.ms)),input:usage('input'),cached:usage('cached'),
        output:usage('output'),usd:usage('usd')?.toFixed(3)??'-'
      }
    }
    const p={both:0,current:0,proposed:0,neither:0}
    const deltas=[]
    for(const a of current){
      const b=proposed.find(r=>r.round===a.round&&r.task===a.task)
      if(strict(a)&&strict(b)){
        p.both++
        deltas.push(b.ms-a.ms)
      }else if(strict(a))p.current++
      else if(strict(b))p.proposed++
      else p.neither++
    }
    pairs[group]={...p,medianDeltaMs:median(deltas)}
  }
  return {table,pairs}
}

if(require.main===module){
  const [first,repeat,file]=process.argv.slice(2)
  const data=validate(first?collect(first,repeat):json(savedResults))
  if(first)fs.writeFileSync(file,JSON.stringify(data).replace(',"rows":[{',',"rows":[\n{').replaceAll('},{"group":','},\n{"group":')+'\n',{flag:'wx'})
  const {table,pairs}=summarize(data.rows)
  console.table(table)
  console.table(pairs)
  for(const row of data.rows.filter(r=>!strict(r)))console.log(row.group,key(row),row.failed.join(' '),row.denied?'denied':'')
}

module.exports={validate,semantic,summarize}
