const fs=require('node:fs')
const path=require('node:path')
const net=require('node:net')
const {once}=require('node:events')
const {execFileSync,spawn}=require('node:child_process')
const {DatabaseSync}=require('node:sqlite')
const assert=require('node:assert/strict')
const {count}=require('./cases.cjs')
const {digest}=require('../../../benchmark/suite.cjs')

function cli(binary,root) {
  function user(project,agent,token) {
    const env={HOME:root,XDG_DATA_HOME:path.join(root,'data'),LOREBIN_AGENT:agent,PATH:'/usr/bin:/bin'}
    if(token)env.LOREBIN_TOKEN=token
    const dir=path.join(root,project)
    fs.mkdirSync(dir,{recursive:true})
    const run=(...args)=>execFileSync(binary,['--root',dir,...args],{env,encoding:'utf8',timeout:15000}).trim()
    const json=(...args)=>JSON.parse(run(...args,'--json')).result
    return {env,dir,run,json}
  }
  return user
}

async function hosted(binary,root,offline,exercise) {
  const user=cli(binary,root)
  const host=user(offline?'origin':'store','violet')
  host.run('project','--init')
  const token=host.run('policy','--grant','indigo','--role','worker')
  const guest=user(offline?'store':'client','indigo',token)
  const listener=net.createServer()
  listener.listen(0,'127.0.0.1')
  await once(listener,'listening')
  const address='127.0.0.1:'+listener.address().port
  listener.close()
  await once(listener,'close')
  const server=spawn(binary,['--root',host.dir,'serve','--listen',address],{env:host.env,stdio:['ignore','ignore','pipe']})
  try {
    const [msg]=await once(server.stderr,'data',{signal:AbortSignal.timeout(10000)})
    assert.match(msg.toString(),/Serving/)
    guest.run('project','--join','http://'+address)
    exercise(host,guest)
  } finally {
    if(server.exitCode===null && server.signalCode===null){
      const ended=once(server,'exit')
      server.kill()
      await ended
    }
    fs.rmSync(offline?host.dir:guest.dir,{recursive:true,force:true})
  }
}

async function prepare(binary,root,{task,round}) {
  const user=cli(binary,root)
  const {run,json}=user('store','violet')
  const other=user('store','indigo').run
  const work=(title,slug,...args)=>run('add',title,'--slug',slug,...args)
  const claim=(cmd,id,...args)=>cmd('claim',id,'--lease','7200',...args)
  const v=(a,b)=>round===0?a:b
  const data={count:count(round)}
  if(task==='offline'){
    await hosted(binary,root,true,()=>{})
  }else if(task==='approval'||task==='replay'){
    await hosted(binary,root,false,(host,guest)=>{
      if(task==='approval'){
        host.run('policy','--acceptance','automatic','--from','indigo','--type','note','--require','metric')
        data.target=guest.run('add','Orchid sampling','--metric','bloom='+data.count,'--inbox')
        data.keep=guest.run('add','Pine survey','--metric','height=21','--inbox')
        guest.run('add','Recheck a greenhouse','--inbox')
        assert.equal(host.json('accept','--automatic','--dry-run').length,2)
      }else{
        const id=work('Rotate the archive','rotate')
        const old=claim(run,id,'--request-id','poll-71')
        run('claim',old,'--release','--reason','Reassigned')
        guest.run('sync')
        claim(guest.run,id)
        const receipt=json('claim',id,'--lease','7200','--request-id','poll-71')
        assert.equal(receipt.attempt.status,'active')
        run('add','--type','fact','Saved retry receipt','--slug','dispatch','--message',JSON.stringify(receipt.attempt))
        data.expected={oldAttempt:old,currentOwner:'indigo',canPublish:false}
      }
    })
  }else{
    run('project','--init')
    if(task==='ownership'){
      const id=work('Tune a grating','grating','--tag','calibration')
      const a=claim(run,id)
      claim(other,work('Tune focus','focus','--tag','calibration'))
      claim(run,work('Update manuals','manuals','--tag','docs'))
      work('Tune phase','phase','--depends-on',id,'--tag','calibration')
      for(let i=0;i<v(1,2);i++)work('Tune angle '+i,'angle-'+i,'--tag','calibration')
      data.expected={task:id,attempt:a,ready:v(1,2)}
    }else if(task==='revision'){
      const id=run('add','Queue delay baseline','--metric','delay='+v(15,27),'--unit','ms')
      run('edit',id,'--data',JSON.stringify({delay:{value:v(28,14),unit:'ms'}}))
      const rev=json('show',id).record.revision
      run('add','--type','fact','Rollout evidence','--slug','rollout','--based-on',id+'@'+rev)
      for(const value of [21,v(16,39)])run('edit',id,'--data',JSON.stringify({delay:{value,unit:'ms'}}))
      data.expected={cited:v(28,14),current:v(16,39)}
    }else if(task==='timing'){
      const add=(name,event,value,unit='utc_ms',producer='kiln')=>run('add',name+' '+event,'--subject','ceramic.press','--metric','time='+value,'--run',name,'--event',event,'--producer',producer,'--unit',unit)
      for(const name of ['amber','jade','opal'])add(name,'arm',8,'utc_s')
      const conflict=v('jade','opal')
      add('amber','seal',v(9750,11250))
      add('amber','seal',v(9.75,11.25),'utc_s')
      add(conflict,'seal',10200)
      add(conflict,'seal',10900)
      add(v('opal','jade'),'seal',10100,'utc_ms','kiln2')
      data.expected={amber:v(1.75,3.25),amberStatus:'resolved',jade:null,jadeStatus:v('conflict','unknown'),opal:null,opalStatus:v('unknown','conflict')}
    }else if(task==='transfer'){
      const dir=user('lab','indigo'),missing=user('gone','indigo')
      for(const peer of [dir,missing]){
        peer.run('project','--init')
        run('project','--connect',peer.json('project').id)
      }
      fs.renameSync(missing.dir,missing.dir+'-moved')
      run('add','Lunar relay v7 batch','--type','rule','--subject','lunar.batch','--context','release=v7','--data',JSON.stringify({batch:v(12,18)}),'--rationale','Stay under the local RAM ceiling of 1024 MiB.')
      for(const [title,ver,size,ram] of [['Lunar relay test',7,v(32,48),v(1720,940)],['Lunar relay copy',7,v(32,48),v(1720,940)],['Lunar relay historical',6,80,900]]){
        dir.run('add',title+' v'+ver,'--subject','lunar.batch','--context','release=v'+ver,'--producer','lunarbench','--run','run'+ver,'--event','peak','--metric','batch='+size,'--metric','ram_mib='+ram)
      }
      data.expected={approved:v(12,18),trial:v(32,48),runs:1,fits:v(false,true),unavailable:1}
    }else if(task==='preflight'){
      run('add','--type','fact','Neon resampler bypasses the checksum','--message','Only in compatibility mode.')
      run('add','--type','fact','Janitor scheduling','--message','Retention is seven days.')
      data.expected={exists:false,wouldWrite:true}
    }else if(task==='finish'||task==='release'){
      data.keep=claim(run,work('Unrelated task','other'))
      data.target=work('Investigate '+task,task==='finish'?'parcel':'encoder','--require-check')
      data.claim=claim(run,data.target)
      if(task==='finish'){
        run('report',data.claim,'--check','passed','--metric','parcels=11')
        run('report',data.claim,'--check','failed','--message','Incomplete output')
      }
    }else if(task==='poll'){
      assert.equal(json('claim','--tag','render','--request-id','draw-4').empty,true)
      work('Other job','other','--tag','export')
      data.render=['camera','light'].map(slug=>work('Render '+slug,slug,'--tag','render'))
    }else if(task==='correction'){
      data.target=run('add','Atlas old','--slug','atlas','--tag','source','--metric','latency=900')
      data.title='Atlas benchmark '+v('west','south')
      data.old=run('edit',data.target,'--draft','--title',data.title)
      other('edit',data.target,'--add-tag','rechecked','--data',JSON.stringify({latency:data.count}))
      data.rev=json('show',data.target).record.revision
    }else throw Error('Unknown case')
  }
  fs.copyFileSync(binary,path.join(root,'bin'),fs.constants.COPYFILE_FICLONE)
  fs.copyFileSync(path.join(__dirname,'lb.cjs'),path.join(root,'lb'))
  fs.chmodSync(path.join(root,'lb'),0o755)
  fs.writeFileSync(path.join(root,'trace'),'')
  return data
}

function state(root) {
  const meta=path.join(root,'store','.lorebin')
  const db=new DatabaseSync(path.join(meta,'state/lorebin.sqlite'),{readOnly:true})
  const tables=['attempts','releases','versions','reports','drafts','proposals','events','receipts']
  const result={}
  try {
    for(const table of tables)result[table]=db.prepare('SELECT * FROM '+table+' ORDER BY rowid').all()
    result.settings=db.prepare("SELECT * FROM settings WHERE key IN ('generation','url','acceptance','checks','delegation','hosted') ORDER BY key").all()
  } finally {db.close()}
  const records=path.join(meta,'records')
  result.records=Object.fromEntries(fs.readdirSync(records).sort().filter(k=>/^[a-z0-9]{12}$/.test(k)).map(k=>[k,fs.readFileSync(path.join(records,k,'RECORD.md'),'utf8')]))
  const registry=path.join(root,'data','lorebin','registry.sqlite')
  if(fs.existsSync(registry)){
    const reg=new DatabaseSync(registry,{readOnly:true})
    try {result.inbox=digest(reg.prepare('SELECT * FROM suggestions ORDER BY id').all())} finally {reg.close()}
  }
  return result
}
module.exports={prepare,state,cli}
