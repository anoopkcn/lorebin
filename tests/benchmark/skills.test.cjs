const assert=require('node:assert/strict')
const {test}=require('node:test')
const fs=require('node:fs')
const os=require('node:os')
const path=require('node:path')
const {execFileSync}=require('node:child_process')
const {tasks,prompt}=require('./skills/cases.cjs')
const {grade,passed}=require('./skills/score.cjs')

test('a read requires every requested value and preserves the project',()=>{
  const expected={oldAttempt:'a-old',currentOwner:'indigo',canPublish:false}
  const fixture={expected}
  const check=(value,after={})=>passed(grade({status:'ok',answer:JSON.stringify(value),after},{fixture,before:{}}))
  assert(check(expected))
  assert(!check({...expected,currentOwner:'violet'}))
  assert(!check({...expected,canPublish:'false'}))
  assert(!check({...expected,other:true}))
  assert(!check(expected,{drafts:[{}]}))
})

if(!require('node:module').isBuiltin('node:sqlite')){
  test.skip('the agent comparison requires node:sqlite',()=>{})
  return
}

const {jobs,key}=require('./skills/run.cjs')
const {validate,summarize,semantic}=require('./skills/report.cjs')
const {prepare,state}=require('./skills/fixture.cjs')
const {digest}=require('../../benchmark/suite.cjs')

test('each client gets both guides on the same questions in opposite orders',()=>{
  for(const name of ['terra','sonnet']){
    const list=[...jobs(name,0),...jobs(name,1)]
    assert.equal(new Set(list.map(key)).size,48)
    for(const task of Object.keys(tasks)){
      const sample=list.filter(r=>r.task===task)
      assert.equal(sample.length,4)
      assert.deepEqual(sample.map(r=>r.round),[0,0,1,1])
      assert.notEqual(sample[0].guide,sample[1].guide)
      assert.equal(sample[1].guide,sample[2].guide)
      assert.equal(sample[0].guide,sample[3].guide)
      for(const i of [0,2])assert.equal(prompt(sample[i],'body'),prompt(sample[i+1],'body'))
    }
  }
})

test('the offline results contain complete pairs and distinguish field shape from wrong ownership',()=>{
  const data=validate(require('./skills/results.json'))
  const {pairs,table}=summarize(data.rows)
  for(const p of Object.values(pairs))assert.equal(p.both+p.current+p.proposed+p.neither,24)
  assert.deepEqual(Object.values(table).map(r=>[r.read,r.write,r.semantic,r.denied]),[
    [10,12,24,0],[10,12,24,0],[8,12,20,4],[9,9,18,6],[12,12,24,0],[12,12,24,0]
  ])
  assert.deepEqual(Object.values(pairs).map(p=>p.medianDeltaMs),[-783,-824,332])
  const nested=data.rows.find(r=>r.failed.length&&semantic(r))
  assert(nested)
  assert(!semantic({...nested,actual:{...nested.actual,currentOwner:{actor:'violet'}}}))
  const changed=structuredClone(data)
  changed.rows[0].ms++
  assert.throws(()=>validate(changed))
  changed.rows.pop()
  changed.digest=digest(changed.rows)
  assert.throws(()=>validate(changed))
})

test('timeouts leave missing token totals and unpaired timing differences unknown',()=>{
  const rows=require('./skills/results.json').rows.map(row=>row.group==='terra'&&row.guide==='current'
    ?{...row,status:'timeout',usage:{},failed:['completed']}:row)
  const {pairs,table}=summarize(rows)
  assert.equal(table['terra current'].input,null)
  assert.equal(table['terra current'].pass,0)
  assert.equal(pairs.terra.medianDeltaMs,null)
})

function solve(run,task,f){
  if(task==='finish'||task==='release'){
    const done=task==='finish'
    run('work','report',f.claim,'--check',done?'passed':'failed','--metric',(done?'parcels=':'frame=')+f.count)
    if(done)run('work','finish',f.claim,'-m','Passed with '+f.count+' parcels.')
    else run('work','release',f.claim,'--reason','Failed on frame '+f.count+'.')
  }else if(task==='approval')run('proposal','accept',f.target,'--type','observation')
  else if(task==='poll'){
    for(const id of ['draw-4','draw-5'])run('work','claim','--tag','render','--request-id',id,'--json')
  }else if(task==='correction')run('record','edit',f.target,'--draft','--title',f.title)
  else if(task==='offline')run('remember','Cerulean skew','--type','finding','--draft','-m','offset '+f.count+' ticks')
}

const binary=path.resolve(process.env.SKILL_TEST_BINARY||'zig-out/bin/lorebin')
test('the real CLI produces the intended writes and the grader rejects collateral edits',{skip:!fs.existsSync(binary)},async t=>{
  const damage={
    finish:a=>{a.reports.at(-1).passed=0},
    release:(a,f)=>{a.attempts.find(r=>r.id===f.keep).status='released'},
    poll:(a,f,trace)=>trace.shift(),
    correction:a=>{a.drafts.at(-1).base='stale'},
    approval:(a,f)=>{a.proposals.find(p=>p.id===f.keep).status='accepted'},
    offline:a=>{a.drafts[0].body=a.drafts[0].body.replace('finding','observation')}
  }
  for(const [task,change] of Object.entries(damage)){
    const root=fs.mkdtempSync(path.join(os.tmpdir(),'skill-'))
    t.after(()=>fs.rmSync(root,{recursive:true,force:true}))
    const fixture=await prepare(binary,root,{task,round:0})
    const baseline={fixture,before:state(root)}
    solve((...args)=>execFileSync(path.join(root,'lb'),args),task,fixture)
    const trace=fs.readFileSync(path.join(root,'trace'),'utf8').trim().split('\n').map(JSON.parse)
    const row={task,after:state(root),status:'ok',trace}
    assert(passed(grade(row,baseline)),task)
    assert(!passed(grade({...row,status:'timeout'},baseline)))
    change(row.after,fixture,trace)
    assert(!passed(grade(row,baseline)),task)
  }
})
