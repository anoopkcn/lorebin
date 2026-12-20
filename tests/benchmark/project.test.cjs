const test = require('node:test')
const assert = require('node:assert/strict')
const path = require('node:path')
const {revision,tasks,category} = require('./project/cases.cjs')
const {read,archivedRecords,convertRecordHeader} = require('./project/fixture.cjs')
const {names,arms,schedule,prompt,parseAnswer,analyze} = require('./project/run.cjs')
const {passed,lookup,median,compare,difference,validate,groups} = require('./project/score.cjs')
const {titles,report} = require('./project/report.cjs')
const {questions,compare:compareLookups} = require('./project/lookup.cjs')
const chart = require('./project/chart.cjs')
const file = name=>read(path.join(__dirname,'project',name))

test('historical lookup fixtures translate metadata and preserve quoted evidence',()=>{
  const body = '\n\n## Example\n\n- TYPE: observation\n- METRIC: time=99\n'
  assert.equal(convertRecordHeader('# Run\n\n- TYPE: observation\n- METRIC: time=1.5\n- METRIC: rows=2'+body),
    '# Run\n\n- TYPE: note\n- DATA: {"time":1.5,"rows":2}'+body)
  assert.equal(convertRecordHeader('# Limit\n\n- TYPE: decision\n- VALUE: Single writer'+body),
    '# Limit\n\n- TYPE: rule\n- DATA: {"policy":"Single writer"}'+body)
})

test('the 30 questions include real proposed diffs, investigations, measurements and missing values',()=>{
  assert.equal(Object.keys(tasks).length,30)
  assert.deepEqual(Object.keys(titles),Object.keys(tasks))
  assert.equal(new Set(Object.values(tasks).map(t=>t.question)).size,30)
  for (const [type,n] of Object.entries({review:10,investigation:10,measurement:6,uncertainty:4})) {
    assert.equal(Object.values(tasks).filter(t=>category(t)===type).length,n)
  }
  for (const task of Object.values(tasks)) {
    assert(task.sources.length || Object.values(task.answer).every(v=>v===null))
    for (const source of task.sources) assert.match(source,/^[a-z0-9]{12}$/)
    if (task.edit) assert.notEqual(task.edit[1],task.edit[2])
    assert.deepEqual(parseAnswer(JSON.stringify(task.answer)),task.answer)
  }
})

test('rotate all six orders for each client and keep the question fixed',()=>{
  assert.deepEqual(Object.keys(names),['sonnet','terra'])
  assert.throws(()=>schedule('unknown'))
  for (const name of Object.keys(names)) {
    const jobs = schedule(name)
    assert.equal(jobs.length,90)
    const orders = new Map()
    for (const [key,task] of Object.entries(tasks)) {
      const trio = jobs.filter(j=>j.task===key)
      assert.deepEqual(trio.map(j=>j.arm).sort(),arms.slice().sort())
      const order = trio.map(j=>j.arm).join('/')
      orders.set(order,(orders.get(order) || 0)+1)
      for (const job of trio) {
        const q = prompt(name,job)
        assert(q.startsWith(task.question+'\n'))
        assert.equal(q.includes('local Git history'),job.arm!=='lorebin')
        assert.equal(q.includes('no Git history'),job.arm==='lorebin')
        assert.equal(q.includes('original project records'),job.arm!=='git')
        for (const id of task.sources) assert(!q.includes(id))
      }
    }
    assert.equal(orders.size,6)
    for (const n of orders.values()) assert.equal(n,5)
  }
})

test('require every answer field, explicit nulls, the deadline and a clean checkout',()=>{
  const trial = {task:'latency',status:'ok',answer:parseAnswer('Answer\n{"p99":null,"maxRows":2048}'),intact:true}
  assert(passed(trial))
  for (const wrong of ['{}','{"maxRows":2048}','{"maxRows":2048,"p99":0}','{"maxRows":2048,"p99":null,"extra":1}']) {
    assert(!passed({...trial,answer:parseAnswer(wrong)}))
  }
  for (const invalid of ['{"a":false}','{"a":"2048"}','{} {}','{"a":1.5}','[1]','not JSON']) assert.equal(parseAnswer(invalid),null)
  for (const status of ['timeout','turn_limit','error']) assert(!passed({...trial,status}))
  assert(!passed({...trial,intact:false}))
})

test('count completed client calls separately from shell commands in a batch',()=>{
  const events = [
    {type:'item.completed',item:{type:'command_execution',command:'git show HEAD'}},
    {type:'item.completed',item:{type:'command_execution',command:'./lb review --diff'}},
    {type:'item.completed',item:{type:'tool_call'}},
    {type:'item.completed',item:{type:'agent_message',text:'{"found":1}'}},
    {type:'turn.completed',usage:{input_tokens:900,cached_input_tokens:700,output_tokens:40}}
  ]
  const row = analyze('terra',events,false,0)
  assert.deepEqual(row.answer,{found:1})
  assert.equal(row.calls,1)
  assert.equal(row.input,900)
  assert.equal(row.output,40)
  assert.equal(analyze('terra',events.slice(0,4),false,0).input,null)
  assert.equal(row.review,1)
  assert.equal(row.history,1)
  assert(lookup({...row,arm:'lorebin'}))
  assert(!lookup({...row,arm:'git',recordPath:true}))
  const timeout = analyze('terra',events,true,124)
  assert.equal(timeout.calls,1)
  assert.equal(timeout.status,'timeout')
  assert.equal(timeout.answer,null)
})

test('match actual tasks across the three successful setups before comparing timing and calls',()=>{
  const rows = schedule('sonnet').map(job=>({...job,intact:true,status:'ok',answer:tasks[job.task].answer,ms:200,calls:4}))
  Object.assign(rows.find(r=>r.task==='retries' && r.arm==='records'),{status:'timeout',ms:180000,calls:80})
  rows.find(r=>r.task==='reader' && r.arm==='git').answer=null
  const {all,paired,shared} = compare(rows)
  assert.equal(all.records.passed,29)
  assert.equal(all.records.calls,196)
  assert.equal(shared.length,28)
  for (const key of arms) {
    assert.equal(paired[key].calls,112)
    assert.equal(paired[key].medianMs,200)
  }
  assert.deepEqual(difference(rows,'git','lorebin'),{both:29,gained:1,lost:0,neither:0})
  assert.deepEqual(difference(rows,'git','records'),{both:28,gained:1,lost:1,neither:0})
  rows.find(r=>r.task==='reader' && r.arm==='records').answer=null
  assert.deepEqual(difference(rows,'git','records'),{both:28,gained:0,lost:1,neither:1})
  assert.equal(median([0,5,4,50]),4.5)
  assert.equal(median([]),null)
})

test('lookup diagnostics count only cases with a designated record and keep unknowns separate',()=>{
  const {fixture,rows,summary} = JSON.parse(file('lookup.json'))
  assert.equal(fixture.revision,revision)
  assert.equal(fixture.records.count,archivedRecords.count)
  assert.notEqual(fixture.records.hash,archivedRecords.hash)
  assert.deepEqual(rows.map(r=>r.task),Object.keys(tasks))
  for (const row of rows) {
    const variants = questions(row.task)
    const {tools,format} = variants
    assert.equal(variants.recall,tasks[row.task].question)
    assert(variants.instructions.includes(variants.recall))
    assert(variants.session.includes('Git history') && !variants.session.includes('\n'))
    assert(tools.startsWith(variants.recall) && tools.includes('Git history') && !tools.includes('JSON object'))
    assert(format.startsWith(variants.recall) && format.includes('JSON object') && !format.includes('Git history'))
    assert.deepEqual(row.after,row.before)
    assert.equal(Boolean(row.after.review),Boolean(tasks[row.task].edit))
    assert.deepEqual(Object.keys(row.after).filter(k=>k!=='review'),Object.keys(variants))
    for (const hits of Object.values(row.after)) {
      assert(hits.length<=3)
      assert.equal(new Set(hits).size,hits.length)
    }
  }
  for (const kind of ['recall','prose','instructions','session','tools','format','review']) {
    const result = compareLookups(rows,kind)
    assert.deepEqual(result,summary[kind])
    assert.deepEqual([result.cases,result[1].after,result[3].after],kind==='review'?[10,5,8]:[28,26,27])
  }
})

test('equal first-hit counts can hide different questions gained and lost',()=>{
  const planner = tasks.planner.sources[0], boundary = tasks.boundary.sources[0]
  const result = compareLookups([
    {task:'planner',before:{review:[boundary,planner]},after:{review:[planner]}},
    {task:'boundary',before:{review:[boundary]},after:{review:[]}}
  ],'review')
  assert.deepEqual(result[1],{before:1,after:1,gains:['planner'],losses:['boundary']})
  assert.deepEqual(result[3],{before:2,after:1,gains:[],losses:['boundary']})
})

test('replay all 180 published attempts against the schedule and patches',()=>{
  const data = JSON.parse(file('results.json'))
  const lookups = JSON.parse(file('lookup.json'))
  validate(data)
  assert.deepEqual(data.fixture,lookups.fixture)
  const patches = Object.fromEntries(lookups.rows.map(row=>[row.task,row.patch]))
  const {overall,sections,models:byModel} = groups(data)
  const invalid = []
  for (const [name,run] of Object.entries(data.runs)) {
    for (const row of run.rows) {
      assert.equal(row.patch,patches[row.task])
      assert.equal(row.status,'ok')
      if (row.answer===null) invalid.push([name,row.task,row.arm])
    }
    const {shared,paired} = byModel[name]
    for (const arm of arms) assert.equal(paired[arm].count,shared.length)
    for (const task of shared) assert(run.rows.filter(r=>r.task===task).every(passed))
  }
  assert.deepEqual(invalid,[['sonnet','append','git'],['sonnet','append','lorebin'],['sonnet','names','git']])
  assert.deepEqual(arms.map(arm=>overall[arm].passed),[51,58,59])
  assert.deepEqual(arms.map(arm=>sections.measurement[arm].passed),[4,11,12])
  assert.deepEqual(arms.map(arm=>overall[arm].lookups),[0,27,23])
  for (const arm of arms) {
    assert.equal(overall[arm].count,60)
    assert.equal(overall[arm].passed,Object.values(sections).reduce((n,s)=>n+s[arm].passed,0))
  }
})

test('reject incomplete runs, changed prompts, mismatched patches and private client fields',()=>{
  const data = JSON.parse(file('results.json'))
  for (const edit of [
    (run)=>run.rows.pop(),
    (run)=>run.rows[0].prompt='0'.repeat(64),
    (run)=>run.rows[0].patch='0'.repeat(64),
    (run)=>run.rows[0].intact=false,
    (run)=>run.rows[0].calls=-1,
    (run)=>run.rows[0].input=null,
    (run)=>run.rows[0].privateLog='example',
    (run)=>run.rows[0].answer={test:false},
    (run)=>run.protocol='0'.repeat(64)
  ]) {
    const changed = structuredClone(data)
    edit(changed.runs.sonnet)
    assert.throws(()=>validate(changed))
  }
})

test('regenerate the report and both published figures offline',()=>{
  const raw = file('results.json')
  const data = JSON.parse(raw)
  assert.equal(report(data),file('RESULTS.md'))
  assert.equal(chart(data),file('../../../website/assets/project.svg'))
  assert.equal(chart(data,true),file('../../../website/assets/project-mobile.svg'))
  assert.doesNotMatch(raw+report(data)+chart(data)+chart(data,true),/\/private\/tmp\/|\/Users\//i)
})
