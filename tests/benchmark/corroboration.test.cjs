const assert = require('node:assert/strict')
const {test} = require('node:test')
if(!require('node:module').isBuiltin('node:sqlite')){
  test.skip('corroboration fixtures require Node with node:sqlite',()=>{})
  return
}
const {fixture,groupByContent,groupByReceipt,audit,names} = require('./corroboration/cases.cjs')
const {files} = require('./corroboration/run.cjs')
const {evaluate,totals} = require('./corroboration/report.cjs')
const saved = require('./corroboration/results.json')

test('identical stored records can describe one run or two',()=>{
  const copy=fixture('unmarkedCopy'),independent=fixture('independent')
  assert.deepEqual(files(copy),files(independent))
  assert.equal(copy.events.length,1)
  assert.equal(independent.events.length,2)
  assert.deepEqual(independent.reports.map(r=>r.receipt),[['east',1],['west',1]])
  assert.equal(groupByReceipt(copy.reports).confirmed,1)
  assert.equal(groupByReceipt(independent.reports).confirmed,2)
  assert.equal(audit(independent,groupByContent(independent.reports)).lost,1)
})

test('execution receipts tolerate copies and leave missing identities unknown',()=>{
  for(const name of ['direct','reworded','chain']){
    const f=fixture(name)
    const result=groupByReceipt(f.reports)
    assert.equal(result.confirmed,1)
    assert.equal(result.visible.length,1)
    assert.equal(result.conflict,false)
  }
  const missing=groupByReceipt(fixture('unattributed').reports)
  assert.equal(missing.visible.length,2)
  assert.equal(missing.confirmed,0)
  assert.equal(missing.unknown,2)
})

test('disagreement about one execution differs from two executions with different results',()=>{
  const one=groupByReceipt(fixture('transcription').reports)
  const two=groupByReceipt(fixture('differentResults').reports)
  assert.deepEqual(one.visible.map(r=>r.record.accepted),[8,7])
  assert.deepEqual(two.visible.map(r=>r.record.accepted),[8,7])
  assert(one.conflict && one.confirmed===1)
  assert(!two.conflict && two.confirmed===2)
})

test('saved comparison preserves the complete set of values and both current runs under pressure',()=>{
  const rows=evaluate(saved)
  assert.deepEqual(rows.map(r=>r.name),names)
  assert.deepEqual(totals(rows).map(r=>[r.distinct,r.lost,r.repeated]),[[20,3,12],[18,5,1],[23,0,15],[23,0,0]])
  assert.deepEqual(rows.filter(r=>r.before.lost).map(r=>r.name),['sameTask','differentResults','transcription'])
  assert(rows.every(r=>r.after.lost===0 && r.after.shown===r.reports))
  assert(rows.every(r=>r.receipt.lost===0 && r.receipt.repeated===0))
  assert.equal(rows.find(r=>r.name==='lateCopies').before.currentRuns,1)
  for(const name of ['crowded','lateCopies','competingVersions']){
    assert.equal(rows.find(r=>r.name===name).after.currentRuns,2)
  }
  const edited=structuredClone(saved)
  edited.rows[0].after.reverse()
  assert.throws(()=>evaluate(edited))
})

test('a follow-up retrieves the run deferred by the first ranking window',()=>{
  const pressure=require('./corroboration/pressure.json')
  assert.deepEqual(pressure.map(r=>r.binary),[saved.before,saved.before,saved.after,saved.after])
  assert.deepEqual(pressure.map(r=>r.reports),[7,1000,7,1000])
  assert.deepEqual(pressure.map(r=>r.runs),[1,1,2,1])
  assert.deepEqual(pressure.map(r=>r.deferred),[0,984,0,984])
  assert(pressure.every(r=>r.specific===2))
  assert.equal(pressure[3].expanded,3)
})
