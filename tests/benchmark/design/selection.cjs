const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {fixture} = require('../corroboration/cases.cjs')
const {setup} = require('../corroboration/run.cjs')

function crowded(n) {
  const f=fixture('lateCopies')
  while(f.reports.length<n){
    const first=f.reports[0]
    const id=String(f.reports.length+1).padStart(12,'0')
    f.reports.push({...first,record:{...first.record,id}})
  }
  return f
}

function check(home,bin,n) {
  const f=crowded(n)
  const second=f.reports[1].record
  second.title='Quartz import'
  second.accepted=7
  const {run}=setup(home,bin,f)
  const query=(project,...args)=>JSON.parse(run(project,'recall',...args,'--json')).result
  const ids=result=>result.matches.filter(m=>m.role==='lead').map(m=>Number(m.record.id))
  const broad=query('local','--connected','quartz','--limit','3')
  assert.deepEqual(ids(broad),[1,2])
  assert.equal(broad.omitted,n-2)
  assert.equal(broad.coverage.deferred,n-16)
  assert.equal(broad.coverage.record_limit_reached,true)
  assert.deepEqual(broad.matches.slice(1).map(m=>m.content.observation.metrics[0].value),[8,7])
  const local=query('lab','quartz','--limit','2')
  assert.deepEqual(local.matches.map(m=>m.content.observation.metrics[0].value),[8,8])
  const connected=query('lab','--connected','quartz','--limit','2')
  assert.deepEqual(connected.matches.map(m=>m.content.observation.metrics[0].value),[8,7])
  if(n<=1000){
    const all=query('local','--connected','quartz','--limit',String(n+1),'--max-bytes','100000')
    assert.equal(all.omitted,0)
    assert.equal(new Set(ids(all)).size,n)
    assert.deepEqual(ids(all).slice(0,2),[1,2])
  }
  run('lab','record','edit',second.id,'--when','release=r2')
  const exact=query('local','--connected','quartz r3','--limit','3')
  assert.deepEqual(exact.matches.slice(1).map(m=>m.conditions[0].value),['r3','r3'])
  return {reports:n,deferred:broad.coverage.deferred,metric:ids(broad),release:ids(exact)}
}

if(require.main===module){
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-selection-'))
  try {
    const bin=path.resolve(process.argv[2]||'zig-out/bin/lorebin')
    console.log(JSON.stringify([17,127,128,1000,10000].map(n=>check(path.join(root,String(n)),bin,n)),null,2))
  } finally {
    fs.rmSync(root,{recursive:true,force:true})
  }
}
module.exports={crowded,check}
