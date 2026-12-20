const assert = require('node:assert/strict')
const path = require('node:path')
const {isDeepStrictEqual} = require('node:util')
const {hash} = require('../../../benchmark/suite.cjs')
const {models} = require('../sessions/client.cjs')
const {revision,tasks,category} = require('./cases.cjs')
const {read,intact} = require('./fixture.cjs')
const {names,arms,schedule,prompt,parseAnswer,analyze,protocol,seconds} = require('./run.cjs')

const json = file=>JSON.parse(read(file))
const collectedProtocols = new Set([
  'e69d8d86f9149811fb92b382478e5677d94f0a7730f6426f3408eaa65617d2a6',
  '3650f9051d24fec1dc6da274b2acafab0c24abcfdb2bd0508b8b67c3216c0f68',
  'b4b377d7a0c3357c5b43e2943d94f662245fcb8adde42fc16c1270ad1e64d909'
])
const labels = {git:'Git',lorebin:'Lorebin',records:'Git + Lorebin'}
const categories = {review:'Diff review',investigation:'Investigation',measurement:'Measurement',uncertainty:'Missing information'}
const passed = r=>r.status==='ok' && r.intact && isDeepStrictEqual(r.answer,tasks[r.task].answer)
const lookup = r=>r.arm!=='git' && (r.memory>0 || r.recordPath)
const sum = (rows,key)=>rows.reduce((n,r)=>n+r[key],0)

function median(items) {
  if (!items.length) return null
  const sorted = items.slice().sort((a,b)=>a-b)
  return (sorted[Math.floor((sorted.length-1)/2)]+sorted[Math.floor(sorted.length/2)])/2
}

function stats(rows) {
  return {count:rows.length,passed:rows.filter(passed).length,
    lookups:rows.filter(lookup).length,reviewed:rows.filter(r=>r.review>0).length,
    timeout:rows.filter(r=>r.status==='timeout').length,turns:rows.filter(r=>r.status==='turn_limit').length,
    calls:sum(rows,'calls'),ms:sum(rows,'ms'),input:sum(rows,'input'),output:sum(rows,'output'),
    medianCalls:median(rows.map(r=>r.calls)),medianMs:median(rows.map(r=>r.ms))}
}

function byArm(rows) {
  return Object.fromEntries(arms.map(arm=>[arm,stats(rows.filter(r=>r.arm===arm))]))
}

function compare(rows) {
  const shared = Object.keys(tasks).filter(task=>arms.every(arm=>rows.some(r=>r.task===task && r.arm===arm && passed(r))))
  return {all:byArm(rows),paired:byArm(rows.filter(r=>shared.includes(r.task))),shared}
}

function difference(rows,from,to) {
  const counts = {both:0,gained:0,lost:0,neither:0}
  for (const before of rows.filter(r=>r.arm===from)) {
    const after = rows.find(r=>r.task===before.task && r.arm===to)
    assert(after)
    if (passed(before)) counts[passed(after) ? 'both' : 'lost']++
    else counts[passed(after) ? 'gained' : 'neither']++
  }
  return counts
}

function spread(data) {
  let widest = 0
  for (const run of Object.values(data.runs)) {
    const total = arm=>sum(run.rows.filter(r=>r.arm===arm && category(tasks[r.task])!=='measurement'),'input')
    for (const arm of arms.slice(1)) widest = Math.max(widest,Math.abs(total(arm)/total(arms[0])-1))
  }
  return Math.ceil(widest*100)
}

function validate(data) {
  const {fixture,runs} = data
  assert.deepEqual(Object.keys(data).sort(),['fixture','runs'])
  assert.deepEqual(Object.keys(fixture).sort(),['bare','binary','commits','head','records','revision','tree','version'])
  assert.deepEqual(Object.keys(fixture.records).sort(),['count','hash'])
  assert.equal(fixture.revision,revision)
  assert.match(fixture.version,/^lorebin \d+\.\d+\.\d+$/)
  assert.equal(fixture.records.count,137)
  assert.equal(fixture.commits,315)
  for (const value of [fixture.tree,fixture.head,fixture.bare]) assert.match(value,/^[0-9a-f]{40}$/)
  for (const value of [fixture.records.hash,fixture.binary]) assert.match(value,/^[0-9a-f]{64}$/)
  assert.deepEqual(Object.keys(runs).sort(),Object.keys(names).sort())
  const runner = runs.sonnet.protocol
  assert(collectedProtocols.has(runner) || runner===protocol())
  const patches = new Map()
  for (const [name,run] of Object.entries(runs)) {
    assert.deepEqual(Object.keys(run).sort(),['client','model','protocol','rows','seconds'])
    assert.equal(run.model,models[name][1])
    assert.equal(run.protocol,runner)
    assert.equal(run.seconds,seconds)
    assert(typeof run.client==='string' && run.client.length>0)
    const jobs = schedule(name)
    assert.deepEqual(run.rows.map(({task,arm})=>({task,arm})),jobs)
    for (const [i,row] of run.rows.entries()) {
      assert.deepEqual(Object.keys(row).sort(),
        ['answer','arm','calls','denied','diff','history','input','intact','memory','ms','output','patch','prompt','recordPath','review','status','task'])
      assert.equal(row.prompt,hash(prompt(name,jobs[i])))
      assert.match(row.patch,/^[0-9a-f]{64}$/)
      assert.equal(row.patch===hash(''),!tasks[row.task].edit)
      if (patches.has(row.task)) assert.equal(row.patch,patches.get(row.task))
      patches.set(row.task,row.patch)
      assert(['ok','timeout','turn_limit'].includes(row.status))
      assert.equal(row.intact,true)
      assert.equal(typeof row.recordPath,'boolean')
      for (const field of ['ms','calls','memory','review','diff','history','denied']) {
        assert(Number.isSafeInteger(row[field]) && row[field]>=0)
      }
      for (const field of ['input','output']) {
        assert(row[field]===null ? row.status!=='ok' : Number.isSafeInteger(row[field]) && row[field]>0)
      }
      assert(row.ms>0 && row.review<=row.memory)
      if (row.status!=='ok') assert.equal(row.answer,null)
      if (row.answer!==null) assert.deepEqual(parseAnswer(JSON.stringify(row.answer)),row.answer)
    }
  }
}

function collect(base,out) {
  const fixture = json(path.join(base,'fixture.json'))
  const runs = {}
  for (const name of Object.keys(names)) {
    const dir = path.join(out,name)
    const {fixture:copy,...manifest} = json(path.join(dir,'manifest.json'))
    assert.deepEqual(copy,fixture)
    const rows = schedule(name).map((job,i)=>{
      const trial = path.join(dir,String(i+1).padStart(2,'0'))
      const row = json(path.join(trial,'result.json'))
      assert.equal(read(path.join(trial,'prompt')),prompt(name,job))
      const lines = read(path.join(trial,'events.jsonl')).split('\n')
      if (row.status==='timeout') lines.pop()
      const events = lines.filter(Boolean).map(JSON.parse)
      const replay = analyze(name,events,row.status==='timeout',0)
      const clean = intact(path.join(trial,'project'),job,row.patch,fixture)
      const checked = {...job,patch:row.patch,prompt:row.prompt,ms:row.ms,...replay,intact:clean}
      assert.deepEqual(Object.hasOwn(row,'input') ? row : {...row,input:checked.input,output:checked.output},checked)
      return checked
    })
    runs[name] = {...manifest,rows}
  }
  const data = {fixture,runs}
  validate(data)
  return data
}

function groups(data) {
  const rows = Object.values(data.runs).flatMap(r=>r.rows)
  const sections = Object.fromEntries(Object.keys(categories).map(c=>[c,byArm(rows.filter(r=>category(tasks[r.task])===c))]))
  const models = Object.fromEntries(Object.entries(data.runs).map(([name,run])=>[name,compare(run.rows)]))
  return {overall:byArm(rows),sections,models}
}

module.exports = {names,labels,categories,passed,lookup,median,stats,compare,difference,spread,validate,collect,groups}
