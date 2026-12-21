const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {tasks,fixture} = require('./cases.cjs')
const {prose} = require('./run.cjs')

const bin=path.resolve(process.argv[2]||'zig-out/bin/lorebin')
const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-recall-'))
const budget=2400

function replay(key) {
  const {local,sources,contract,match}=fixture(key)
  const home=path.join(root,key)
  const env={...process.env,HOME:home,XDG_DATA_HOME:path.join(home,'data')}
  const run=(project,...args)=>execFileSync(bin,['--root',path.join(home,project),...args],{env,encoding:'utf8'}).trim()
  const projectIds={}
  for(const name of [key,'foundry']){
    const dir=path.join(home,name)
    fs.mkdirSync(dir,{recursive:true})
    run(name,'project','--init')
    projectIds[name]=fs.readFileSync(path.join(dir,'.lorebin/id'),'utf8').trim()
  }
  run(key,'project','--connect',projectIds.foundry)
  const query=n=>[n.component,n.release,n.parameter].join(' ')
  const records=new Map()
  for(const note of [local,...sources]) {
    const id=run(note.project,'add','--type','fact',query(note),'--message',prose(note))
    records.set(id,note)
  }
  function lookup(command,limit) {
    const args=command.split(' ')
    const {matches}=JSON.parse(run(key,...args,query(contract),'--limit',String(limit),'--max-bytes',String(budget),'--json')).result
    let bytes=0
    const ids=matches.map(hit=>{
      const note=records.get(hit.record.id)
      assert(note && hit.passages.some(p=>p.text===prose(note)))
      for(const p of hit.passages)bytes+=Buffer.byteLength(p.heading)+Buffer.byteLength(p.text)
      if(args.includes('--connected'))assert.equal(hit.project.id,projectIds[note.project])
      if(command==='recall --connected')assert.equal(hit.role,note===local?'local':'lead')
      return note.id
    })
    assert(bytes<=budget)
    return ids
  }
  assert.deepEqual(lookup('recall',4),[local.id])
  const search=lookup('recall --broad --connected',4)
  const recall=lookup('recall --connected',4)
  assert.deepEqual(recall.slice(0,2),[local.id,match])
  assert.deepEqual(lookup('recall --connected',2),[local.id,match])
  return {receiver:key,required:[local.id,match].join(' '),search:search.join(' '),recall:recall.join(' ')}
}

try {
  console.table(Object.keys(tasks).map(replay))
} finally {
  fs.rmSync(root,{recursive:true,force:true})
}
