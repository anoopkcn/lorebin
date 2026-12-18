const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {tasks, files, notes} = require('./sessions/cases.cjs')
const {schedule, arms, expanded} = require('./sessions/run.cjs')
const {decode, models} = require('./sessions/client.cjs')
const {extract, grade, summarize, compare, report, serialize} = require('./sessions/report.cjs')
const chart = require('./sessions/chart.cjs')

test('each model gets a balanced order and repeats it in reverse', () => {
  for (const name of Object.keys(models)) {
    const jobs = schedule(name)
    const order = round => jobs.filter(j=>j.round===round).map(j=>j.task+'/'+j.arm)
    assert.deepEqual(order(1).reverse(),order(2))
    for (const task of Object.keys(tasks)) {
      assert.deepEqual(jobs.filter(j=>j.task===task && j.round===1).map(j=>j.arm).sort(),arms.slice().sort())
    }
    for (const arm of arms) {
      for (let i=0; i<3; i++) assert.equal(jobs.filter((j,k)=>j.arm===arm && k%3===i).length,4)
    }
  }
})

test('the additional Terra trial preserves all source notes and excludes the files-only setup', () => {
  const extra = expanded()
  assert.equal(extra.length,1016)
  assert.deepEqual(extra.filter(([title])=>title!=='Sandbox run').sort(),notes.slice().sort())
  assert.deepEqual(schedule('terra',true),schedule('terra').filter(j=>j.arm!=='none'))
})

test('the trace files reproduce the numeric answers without using the notes', () => {
  const requests = files['traces/cedar.txt'].split(/\s+/)
  const successes = requests.filter(r=>r.endsWith('S'))
  assert.deepEqual(tasks.retry.expected,{
    cap:Math.max(...successes.map(r=>r.length)),
    lost:successes.filter(r=>r.length>2).length,
    saved:requests.reduce((n,r)=>n+Math.max(0,r.length-2),0)
  })
  const csv = name => files['traces/'+name+'.csv'].split('\n').slice(1).map(line=>line.split(',').map(Number))
  const deployment = JSON.parse(files['deployment.json'])
  const {driver,previousBatch} = deployment.parcel
  const trials = csv('parcel').filter(([d])=>d===driver)
  const [,batch,ticks] = trials.filter(t=>!t[3]).sort((a,b)=>a[2]-b[2])[0]
  assert.deepEqual(tasks.batch.expected,{batch,ticks,rejected:trials.find(t=>t[1]===previousBatch)[3]})
  const times = csv('elm')
  const elapsed = times.map(([a,b,c])=>a+b+c)
  const p95 = values => values.sort((a,b)=>a-b)[Math.ceil(values.length*0.95)-1]
  assert.deepEqual(tasks.latency.expected,{p95:p95(elapsed),slow:elapsed.filter(v=>v>900).length,last:p95(times.map(t=>t[2]))})
  const {reserve,replicas} = deployment.billing.north
  const limit = Number(files['approvals/billing.md'].match(/ceiling of (\d+)/)[1])
  assert.deepEqual(tasks.pool.expected,{limit,perReplica:Math.floor((limit-reserve)/replicas),unused:(limit-reserve)%replicas})
})

test('clients count cache hits exactly once and omit reasoning text', () => {
  const terra = decode('terra',[
    {type:'item.completed',item:{type:'command_execution'}},
    {type:'item.completed',item:{type:'tool_call'}},
    {type:'turn.completed',usage:{input_tokens:25,cached_input_tokens:20,output_tokens:9,reasoning_output_tokens:3}}
  ])
  const sonnet = decode('sonnet',[
    {type:'assistant',message:{content:[{type:'tool_use'}]}},
    {type:'result',modelUsage:{'claude-sonnet-5-5':{}},usage:{
      input_tokens:3,cache_read_input_tokens:20,cache_creation_input_tokens:2,output_tokens:9}}
  ])
  const message = (input,output) => ({type:'message_end',message:{role:'assistant',model:'alias-large',
    usage:{input,output,cacheRead:10,cacheWrite:1},content:[{type:'thinking',text:'private'},{type:'text',text:'answer'}]}})
  const pi = decode('blablador',[message(1,4),{type:'tool_execution_start'},message(2,5)])
  assert.equal(pi.answer,'answer')
  for (const row of [terra,sonnet,pi]) assert.deepEqual([row.calls,row.input,row.cached,row.output],[1,25,20,9])
})

test('format and exact answer credit are separate and abstentions must be explicit', () => {
  const score = answer => grade({status:'ok',task:'gap',...extract(answer)})
  assert.equal(score('{"mib":null}').correct,true)
  assert.equal(score('{"mib":null} from the approval').format,'prose')
  assert.equal(score('{"mib":null} from the approval').correct,true)
  assert.equal(score('{"mib":64}').repeated,true)
  for (const answer of ['{}','null','{"mib":"null"}','{"mib":null,"x":1}','{"mib":null} {"mib":64}','{"nested":{"mib":null}}']) {
    assert.equal(score(answer).correct,false)
  }
})

test('totals include failures but only jointly correct sessions enter paired measurements', () => {
  const row = (arm,round,correct,ms) => grade({arm,round,status:'ok',task:'gap',
    ms,calls:2,result:{mib:correct ? null : 32}})
  const rows = [row('none',1,false,10),row('lorebin',2,true,25),row('none',2,true,30),row('lorebin',1,true,40)]
  assert.deepEqual(compare(rows,'none'),{n:1,tools:1,ms:-5,faster:1,fewer:0,gains:1,losses:0})
  assert.equal(summarize(rows.filter(r=>r.arm==='none')).totalMs,40)
  assert.equal(summarize(rows.filter(r=>r.arm==='lorebin')).tools,6)
  assert.equal(summarize([rows[1],{...rows[0],status:'timeout'}]).timeouts,1)
})

test('the stored results reproduce the tables and chart and reject missing or swapped sessions', () => {
  const read = file => fs.readFileSync(path.resolve(__dirname,'sessions',file),'utf8')
  const data = JSON.parse(read('results.json'))
  Object.assign(data.sonnet.rows[0],{input:20,output:5,cached:4,written:2,usd:1})
  assert.doesNotMatch(serialize(data),/"(input|output|cached|written|usd|tokens)"/)
  assert.doesNotMatch(report(data)+chart(data)+chart(data,true),/token|cached input/i)
  assert.equal(serialize(data),read('results.json'))
  assert.equal(report(data),read('RESULTS.md'))
  assert.equal(chart(data),read('../../../website/assets/sessions.svg'))
  assert.equal(chart(data,true),read('../../../website/assets/sessions-mobile.svg'))
  assert.equal(data.large.rows.length,24)
  assert.match(chart(data),/108 fresh sessions/)
  data.terra.rows.reverse()
  assert.throws(()=>report(data))
  data.terra.rows.reverse()
  data.blablador.rows.pop()
  assert.throws(()=>report(data))
})
