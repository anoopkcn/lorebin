const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {hash,digest} = require('../../../benchmark/suite.cjs')
const {ranks} = require('./evidence.cjs')

function measure(binary,previous) {
  const run=(name,...args)=>JSON.parse(execFileSync(process.execPath,[path.join(__dirname,name+'.cjs'),...args],{encoding:'utf8'}))
  const binaryId=bin=>hash(fs.readFileSync(bin))
  const history=run('history',binary)
  let baseline=null
  if(previous){
    baseline=binaryId(previous)
    const earlier=run('history',previous)
    assert.equal(earlier.binary,baseline)
    assert.deepEqual({...earlier,binary:history.binary},history)
  }
  const pressure=run('../corroboration/pressure',...[previous,binary].filter(Boolean))
  const data={binary:binaryId(binary),baseline,node:process.version,platform:process.platform+'-'+process.arch,
    history,pressure,selection:run('selection',binary),updates:run('updates',binary),scale:run('../transfer/scale',binary),
    projects:run('projects',binary),standalone:run('standalone'),shared:run('shared'),access:ranks()}
  return {...data,digest:digest(data)}
}

function validate(saved) {
  const {digest:checksum,...data}=saved
  assert.equal(checksum,digest(data))
  const {binary,baseline,pressure,history,selection,updates,scale,projects,standalone,shared,access}=data
  for(const sample of [history,projects,updates])assert.equal(sample.binary,binary)
  assert.deepEqual(pressure.map(row=>row.binary),[baseline,binary].filter(Boolean).flatMap(id=>[id,id]))
  assert.deepEqual(pressure.slice(-2).map(row=>[row.reports,row.deferred,row.runs]),[[7,0,2],[1000,984,2]])
  assert.deepEqual(selection.map(r=>r.reports),[17,127,128,1000,10000])
  for(const row of selection){
    assert.equal(row.deferred,row.reports-16)
    assert.deepEqual(row.metric,[1,2])
    assert.deepEqual(row.release,[1,row.reports])
  }
  assert.equal(history.older.count,137)
  assert.equal(history.local.ranking,history.single.ranking)
  assert.equal(updates.confirmedAfterWrite,updates.overlap.n)
  assert.equal(updates.newValueDuringRace+updates.oldValueDuringRace,updates.overlap.n)
  assert.deepEqual(scale.filter(r=>r.mode==='recall').map(r=>r.projects),[1,10,100])
  assert.equal(projects.staleRejected,projects.concurrentEdits)
  assert.equal(projects.transfers.length,6)
  assert.equal(projects.transfers.filter(r=>r.rejected).length,3)
  assert.equal(standalone.rounds,standalone.singleWinner)
  assert.equal(shared.races,shared.winners)
  assert.equal(shared.lostReplies,4)
  assert.equal(access[0].isolated,access[1].isolated)
  assert.notEqual(access[0].filtered,access[1].filtered)
  return data
}

if(require.main===module){
  const [bin,previous]=process.argv.slice(2)
  const saved=bin?measure(path.resolve(bin),previous && path.resolve(previous)):require('./results.json')
  const data=validate(saved)
  if(bin)console.log(JSON.stringify(saved,null,2))
  else {
    console.table(data.pressure.map(({reports,runs,deferred,p50,p95})=>({reports,runs,deferred,p50,p95})))
    console.table(['local','single','both','extended'].map(scope=>({scope,...data.history[scope].scores.recall})))
    console.table(data.scale)
    console.log(data.updates,data.standalone,data.shared)
  }
}
module.exports={validate}
