const assert = require('node:assert/strict')
const {test} = require('node:test')
if(!require('node:module').isBuiltin('node:sqlite')){
  test.skip('design checks require Node with node:sqlite',()=>{})
  return
}
const {open,apply,restore,snapshot} = require('./design/authority.cjs')
const {duration,publish,offline,ranks} = require('./design/evidence.cjs')

test('the saved comparison recovers a second run with the original budget and preserves the history controls',()=>{
  const {validate}=require('./design/report.cjs')
  const saved=require('./design/results.json')
  const {baseline,history,pressure}=validate(saved)
  assert.equal(baseline,require('./corroboration/results.json').after)
  assert.deepEqual(pressure.map(r=>r.runs),[2,1,2,2])
  assert.equal(history.both.scores.recall.found,27)
  assert.deepEqual(history.both.scores.recall.misses,history.extended.scores.recall.misses)
  assert.equal(history.followupRank,1)
  const changed=structuredClone(saved)
  changed.selection[0].metric.reverse()
  assert.throws(()=>validate(changed))
})

test('a failure before writing the receipt rolls back the lease and sequence',()=>{
  const db=open(':memory:')
  try {
    const generation='initial'
    apply(db,0,'owner',{generation,op:'add',key:'work',id:'a'})
    const before=snapshot(db)
    const claim={generation,op:'claim',key:'mine'}
    db.exec("CREATE TRIGGER fail BEFORE INSERT ON receipts BEGIN SELECT RAISE(ABORT,'lost storage'); END")
    assert.throws(()=>apply(db,0,'east',claim),/lost storage/)
    assert.deepEqual(snapshot(db),before)
    db.exec('DROP TRIGGER fail')
    const winner=apply(db,0,'west',claim)
    assert.equal(winner.fence,1)
    assert.equal(apply(db,0,'east',claim).empty,true)
    assert.deepEqual(apply(db,31,'west',claim),winner)
    assert.throws(()=>apply(db,31,'west',{generation,op:'renew',id:'a',fence:1,key:'late'}),/stale/)
  } finally {
    db.close()
  }
})

test('independent database connections can claim each standalone job only once',async()=>{
  const {exercise}=require('./design/standalone.cjs')
  assert.equal((await exercise(10)).singleWinner,10)
})

test('standalone recovery completes interrupted materialization and preserves an intervening edit',()=>{
  const {exercise}=require('./design/recovery.cjs')
  assert.deepEqual(exercise(),{recovered:4,conflictsPreserved:1})
})

test('a restored authority cannot reuse a receipt or a cursor with the same sequence',()=>{
  const db=open(':memory:')
  try {
    const edit={op:'submit',key:'write',id:'note',base:0,body:'old',generation:'initial'}
    apply(db,0,'east',edit)
    const past=snapshot(db)
    restore(db,'second')
    assert.throws(()=>apply(db,0,'east',edit),/generation/)
    apply(db,0,'east',{...edit,generation:'second',base:1,body:'new'})
    const latest=snapshot(db)
    assert.equal(past.sequence,latest.sequence)
    assert.notEqual(past.generation,latest.generation)
    assert.notEqual(past.digest,latest.digest)
    assert.equal(latest.drafts[0].body,'new')
  } finally {
    db.close()
  }
})

test('retries, expired workers, stale drafts and restore behave consistently over loopback',async()=>{
  const {exercise}=require('./design/shared.cjs')
  const result=await exercise(10)
  assert.equal(result.lostReplies,4)
  assert.equal(result.winners,10)
})

test('exact answers use the named run and event, normalized time units and a shared clock',()=>{
  const target={project:'warehouse',producer:'east',run:7,subject:'orders'}
  const start={...target,role:'started',event:1,unit:'utc_s',value:33120}
  const finish={...target,role:'restored',event:2,unit:'utc_s',value:34740}
  const distractors=[{project:'other'},{producer:'west'},{run:8},{subject:'invoices'}].map(change=>({...finish,...change,value:38000}))
  const check=(...reports)=>duration([...distractors,start,...reports],target)
  assert.equal(check(),'unknown')
  assert.equal(check(finish,finish),1620)
  assert.equal(check(finish,{...finish,unit:'utc_ms',value:34740000}),1620)
  assert.equal(check({...finish,unit:'utc_ms',value:35160000}),2040)
  assert.equal(check(finish,{...finish,value:35160}),'conflict')
  assert.equal(check(finish,{...finish,unit:'utc_ms',value:35160000}),'conflict')
  assert.equal(check(finish,{...finish,event:3}),'unknown')
  assert.equal(check({...finish,event:null}),'unknown')
  assert.equal(check({...finish,value:32500}),'unknown')
  assert.equal(check({...finish,unit:'local_s'}),'unknown')
})

test('a private source restricts findings and attached work, including missing, stale and circular inputs',()=>{
  const source={project:'lab',id:'same',revision:4}
  const finding={project:'consumer',id:'same',revision:1}
  const records=[
    {...source,body:'detail',requires:[]},
    {...finding,body:'conclusion',requires:[source]},
    {project:'consumer',id:'task',revision:1,body:'attached context',requires:[finding]},
    {project:'consumer',id:'published',revision:1,body:'approved export',requires:[]}
  ]
  const grant={principal:'a',projects:['lab','consumer'],version:1,offlineSeconds:10}
  const allowed=publish(records,grant,100)
  assert.equal(allowed.visible.length,4)
  const revoked={...grant,version:2,projects:['consumer']}
  const restricted=publish(records,revoked,101)
  assert.deepEqual(restricted.visible,[records[3]])
  assert.deepEqual(restricted,publish([records[3]],revoked,101))
  assert.deepEqual(publish(records.slice(1),grant,100).visible,[records[3]])
  assert.deepEqual(publish([{...records[0],revision:5},...records.slice(1)],grant,100).visible.map(r=>r.body),['detail','approved export'])
  assert.deepEqual(publish([{...records[0],requires:[finding]},...records.slice(1)],grant,100).visible,[records[3]])
  assert.equal(offline(allowed,'a',1,109).length,4)
  assert.deepEqual(offline(allowed,'a',1,110),[])
  assert.deepEqual(offline(allowed,'a',2,101),[])
  assert.deepEqual(offline(allowed,'b',1,101),[])
  assert.deepEqual(offline({...allowed,expires:999},'a',1,110),[])
  assert.deepEqual(offline(publish(records,{...grant,offlineSeconds:0},100),'a',1,100),[])
})

test('filtering pooled full-text hits lets hidden documents change the first visible match',()=>{
  const results=ranks()
  assert.notEqual(results[0].filtered,results[1].filtered)
  assert.equal(results[0].isolated,results[1].isolated)
})
