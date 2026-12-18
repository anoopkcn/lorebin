const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {once} = require('node:events')
const {Worker,isMainThread,workerData,parentPort} = require('node:worker_threads')
const {open,apply,snapshot} = require('./authority.cjs')

async function exercise(rounds){
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-workers-'))
  const file=path.join(root,'queue.sqlite')
  const db=open(file)
  const workers=['east','west'].map(actor=>new Worker(__filename,{workerData:{actor,file}}))
  try {
    await Promise.all(workers.map(w=>once(w,'message')))
    for(let i=0;i<rounds;i++){
      const id='task-'+i
      apply(db,0,'owner',{op:'add',key:id,id,generation:'initial'})
      const results=await Promise.all(workers.map(async w=>{
        const reply=once(w,'message')
        w.postMessage(id)
        return (await reply)[0]
      }))
      assert.equal(results.filter(r=>r.id===id && r.fence===1).length,1)
      assert.equal(results.filter(r=>r.empty).length,1)
    }
    const state=snapshot(db)
    assert.equal(state.sequence,rounds*2)
    assert.equal(state.work.filter(w=>w.worker && w.fence===1).length,rounds)
    return {connections:workers.length,rounds,singleWinner:rounds}
  } finally {
    await Promise.all(workers.map(w=>w.terminate()))
    db.close()
    fs.rmSync(root,{recursive:true,force:true})
  }
}

if(!isMainThread){
  const db=open(workerData.file)
  parentPort.on('message',key=>{
    const claim={op:'claim',key,generation:'initial'}
    const result=apply(db,0,workerData.actor,claim)
    assert.deepEqual(apply(db,0,workerData.actor,claim),result)
    parentPort.postMessage(result)
  })
  parentPort.postMessage('ready')
} else if(require.main===module)exercise(100).then(r=>console.log(JSON.stringify(r,null,2)))
module.exports={exercise}
