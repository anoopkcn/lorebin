const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {hash} = require('../../../benchmark/suite.cjs')
const {models,request,decode} = require('../sessions/client.cjs')
const {jobs,prompt,parse} = require('./cases.cjs')
const {read,write,save,config,plan,protocol,wrapper,create,check} = require('./fixture.cjs')
const lookup = require('./lookup.cjs')

const trialPath=(out,i)=>path.join(out,String(i+1).padStart(2,'0'))
const json=file=>JSON.parse(read(file))

function inspect(dir,job,status,access) {
  const {key,arm}=job
  assert.equal(read(path.join(dir,'prompt')),prompt(key))
  assert.deepEqual(json(path.join(dir,'access.json')),access)
  assert.deepEqual(fs.readdirSync(path.join(dir,'project')),['lookup.cjs'])
  assert.equal(read(path.join(dir,'project','lookup.cjs')),wrapper())
  const lines=read(path.join(dir,'events.jsonl')).split('\n')
  if(status==='timeout')lines.pop()
  const events=lines.filter(Boolean).map(JSON.parse)
  const thread=events.find(e=>e.type==='thread.started')?.thread_id
  assert(thread)
  const {answer,calls,input,cached,output}=decode('terra',events)
  const commands=events.filter(e=>e.type==='item.completed' && e.item.type==='command_execution').map(e=>e.item)
  const queries=[]
  let valid=calls>=1 && calls<=2
  for(const item of commands){
    if(item.exit_code!==0 || !item.command.includes('node lookup.cjs ')){
      valid=false
      continue
    }
    const packet=JSON.parse(item.aggregated_output)
    const q=packet.query
    const inner=['"'+q+'"',"'"+q+"'",q].map(s=>'node lookup.cjs '+s)
    const cmd=item.command.replace(/^\/\S+ -lc /,'').replaceAll("'\\''","'")
    if(!inner.some(s=>cmd===s||cmd==="'"+s+"'"))valid=false
    assert.deepEqual(packet,lookup(access,q))
    queries.push(check(key,arm,packet))
  }
  const usage=status==='ok'?{input,cached,output}:{}
  return {thread,row:{...job,status,valid,calls,queries,answer:status==='ok'?parse(answer):null,...usage}}
}

function live(out,bin,run) {
  process.umask(0o077)
  for(const k of Object.keys(process.env))if(/^(REX_|SSH_|GIT_)|KEY$|TOKEN$|SECRET$|PASSWORD$/.test(k))delete process.env[k]
  const meta={plan:plan(),protocol:protocol(),binary:hash(fs.readFileSync(bin)),
    model:models.terra[1],client:execFileSync('codex',['--version'],{encoding:'utf8'}).trim()}
  const file=path.join(out,'plan.json')
  const home=path.join(out,'stores')
  if(!fs.existsSync(out)){
    fs.mkdirSync(out)
    create(home,bin)
    save(file,meta)
  }else assert.deepEqual(json(file),meta)
  console.log(meta)
  if(!run)return
  const threads=new Set()
  for(const [i,job] of jobs.entries()){
    assert.equal(protocol(),meta.protocol)
    const dir=trialPath(out,i)
    const access=config(home,bin,job.key,job.arm)
    const end=path.join(dir,'time.json')
    if(!fs.existsSync(end)){
      if(fs.existsSync(dir))fs.renameSync(dir,fs.mkdtempSync(path.join(out,'interrupted-'))+'/trial')
      fs.mkdirSync(path.join(dir,'project'),{recursive:true})
      write(path.join(dir,'project','lookup.cjs'),wrapper())
      save(path.join(dir,'access.json'),access)
      const question=prompt(job.key)
      write(path.join(dir,'prompt'),question)
      const start=performance.now()
      const {status}=request('terra',dir,question)
      save(end,{ms:Math.round(performance.now()-start),status})
    }
    const {ms,status}=json(end)
    const {row,thread}=inspect(dir,job,status,access)
    assert(!threads.has(thread))
    threads.add(thread)
    console.log(i+1,job.key,job.arm,status,ms,row.calls,row.valid?'ok':'check commands')
  }
}

if(require.main===module){
  const [mode,out,bin='zig-out/bin/lorebin']=process.argv.slice(2)
  assert(['prepare','live'].includes(mode) && out,'Use prepare|live NEW_DIR [BINARY]')
  live(path.resolve(out),path.resolve(bin),mode==='live')
}
module.exports={trialPath,json,inspect}
