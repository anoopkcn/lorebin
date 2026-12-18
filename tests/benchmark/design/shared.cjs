const assert = require('node:assert/strict')
const http = require('node:http')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {once} = require('node:events')
const {randomUUID} = require('node:crypto')
const {open,restore,apply,snapshot,Rejected} = require('./authority.cjs')

async function exercise(rounds){
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-authority-'))
  const file=path.join(root,'project.sqlite'),backup=path.join(root,'backup.sqlite')
  let db=open(file),now=100,generation='initial',lost=0
  const server=http.createServer(async(req,res)=>{
    let body=''
    for await(const part of req)body+=part
    try {
      const result=apply(db,now,req.headers.actor,JSON.parse(body))
      if(req.headers.drop){
        lost++
        res.destroy()
        return
      }
      res.end(JSON.stringify(result))
    } catch(err) {
      if(!(err instanceof Rejected))throw err
      res.writeHead(409)
      res.end(JSON.stringify({error:err.message}))
    }
  })
  const agent=new http.Agent({keepAlive:true})
  function send(actor,r,drop=false){
    return new Promise((resolve,reject)=>{
      const req=http.request({hostname:'127.0.0.1',port:server.address().port,agent,method:'POST',
        headers:drop?{actor,drop:'yes'}:{actor}},res=>{
        let body=''
        res.on('data',chunk=>{body+=chunk})
        res.on('end',()=>resolve(JSON.parse(body)))
      })
      req.on('error',reject)
      req.end(JSON.stringify(r))
    })
  }
  const op=(op,fields={})=>({op,key:randomUUID(),generation,...fields})
  async function retry(actor,r){
    await assert.rejects(send(actor,r,true),{code:'ECONNRESET'})
    const committed=snapshot(db)
    db.close()
    db=open(file)
    const result=await send(actor,r)
    assert(!result.error)
    assert.deepEqual(await send(actor,r),result)
    assert.deepEqual(snapshot(db),committed)
    return result
  }
  async function reject(actor,r,reason){
    const previous=snapshot(db)
    assert.deepEqual(await send(actor,r),{error:reason})
    assert.deepEqual(snapshot(db),previous)
  }
  try {
    server.listen(0,'127.0.0.1')
    await once(server,'listening')
    await reject('visitor',op('claim'),'denied')
    await reject('east',op('add',{id:'a'}),'denied')
    for(const id of ['a','b'])await send('owner',op('add',{id}))
    const request=op('claim')
    const first=await retry('east',request)
    assert.equal(first.id,'a')
    await reject('east',{...request,op:'renew'},'key_reused')
    assert.equal(snapshot(db).work[1].worker,null)
    const lease={id:first.id,fence:first.fence}
    await reject('west',op('renew',lease),'stale')
    now+=25
    const renewal=await retry('east',op('renew',lease))
    now=first.until
    assert.equal((await send('west',op('claim'))).id,'b')
    const report=op('report',{...lease,record:'measurement',value:'8'})
    await retry('east',report)
    now=renewal.until
    await reject('east',op('renew',lease),'stale')
    const replacement=await send('west',op('claim'))
    assert.equal(replacement.id,'a')
    assert.equal(replacement.fence,first.fence+1)
    const current={id:'a',fence:replacement.fence}
    await reject('east',op('report',{...lease,record:'late',value:'8'}),'stale')
    await reject('east',op('finish',{...lease,record:'measurement'}),'stale')
    await reject('west',op('finish',{...current,record:'measurement'}),'check_failed')
    await send('west',op('report',{...current,record:'failed',value:'7'}))
    await reject('west',op('finish',{...current,record:'failed'}),'check_failed')
    await send('west',op('report',{...current,record:'passed',value:'8'}))
    await retry('west',op('finish',{...current,record:'passed'}))
    assert.equal(snapshot(db).work[0].done,1)
    const initial=op('submit',{id:'note',base:0,body:'baseline'})
    await send('east',initial)
    const offline=op('submit',{id:'note',base:1,body:'offline draft'})
    const online=op('submit',{id:'note',base:1,body:'current'})
    await send('west',online)
    await reject('east',offline,'conflict')
    assert.equal(offline.body,'offline draft')
    assert.equal(snapshot(db).drafts[0].body,'current')
    const competing=await Promise.all(['east','west'].map(actor=>send(actor,op('submit',{id:'new',base:0,body:actor}))))
    assert.equal(competing.filter(r=>r.error==='conflict').length,1)
    db.close()
    fs.copyFileSync(file,backup)
    db=open(file)
    const future=op('renew',{id:'b',fence:1})
    const old=await send('west',future)
    const oldSnapshot=snapshot(db)
    assert.equal(old.until,now+30)
    for(const actor of ['east','west'])await send('owner',op('add',{id:'lost-'+actor}))
    db.close()
    db=open(backup)
    generation=randomUUID()
    restore(db,generation)
    await reject('west',future,'generation')
    await reject('east',initial,'generation')
    await reject('west',op('finish',{id:'b',fence:1,record:'passed'}),'stale')
    const restored=await send('east',op('claim'))
    assert.equal(restored.id,'b')
    assert.equal(restored.fence,2)
    assert.notEqual(snapshot(db).generation,oldSnapshot.generation)
    const samples=[]
    for(let i=0;i<rounds;i++){
      const id='race-'+i
      await send('owner',op('add',{id}))
      const start=performance.now()
      const results=await Promise.all(['east','west'].map(actor=>send(actor,op('claim'))))
      samples.push(performance.now()-start)
      assert.equal(results.filter(r=>r.id===id).length,1)
      assert.equal(results.filter(r=>r.empty).length,1)
    }
    const final=snapshot(db)
    assert.equal(final.work.length,rounds+2)
    assert.equal(final.reports.length,3)
    samples.sort((a,b)=>a-b)
    const pct=p=>Number(samples[Math.ceil(samples.length*p)-1].toFixed(3))
    return {races:rounds,winners:rounds,lostReplies:lost,acceptedReports:final.reports.length,
      draftConflicts:2,restores:1,pairedClaimMs:{p50:pct(.50),p95:pct(.95)}}
  } finally {
    agent.destroy()
    server.close()
    db.close()
    fs.rmSync(root,{recursive:true,force:true})
  }
}

if(require.main===module)exercise(100).then(r=>console.log(JSON.stringify(r,null,2)))
module.exports={exercise}
