const assert=require('node:assert/strict')
const fs=require('node:fs')
const path=require('node:path')
const {execFileSync,spawnSync}=require('node:child_process')
const {hash,digest}=require('../../../benchmark/suite.cjs')
const {models,options,decode}=require('../sessions/client.cjs')
const {tasks,schedule,prompt}=require('./cases.cjs')
const {prepare,state}=require('./fixture.cjs')

const read=f=>fs.readFileSync(f,'utf8')
const write=(f,v)=>fs.writeFileSync(f,JSON.stringify(v),{flag:'wx'})
const seconds=180
const root=path.resolve(__dirname,'../../..')
const files=['run.cjs','fixture.cjs','cases.cjs','lb.cjs','../sessions/client.cjs']
const protocol=()=>digest(files.map(f=>hash(read(path.join(__dirname,f)))))
const key=job=>[job.name,job.round,job.task,job.guide].join('-')
function guides(){
  return {current:read(process.env.CURRENT_GUIDE||path.join(root,'skills/lorebin/SKILL.md')),
    proposed:read(process.env.PROPOSED_GUIDE||path.join(root,'DESIGN-SKILL.md'))}
}
function jobs(name,lane){
  assert(['terra','sonnet'].includes(name))
  assert([0,1].includes(lane))
  return [0,1].flatMap(round=>schedule(name,round)).filter(j=>Math.floor(Object.keys(tasks).indexOf(j.task)/2)%2===lane)
}
function launch(name,dir,question){
  const env={...process.env,XDG_DATA_HOME:path.join(dir,'data'),TMPDIR:path.join(dir,'tmp'),
    GIT_CONFIG_GLOBAL:'/dev/null',GIT_CONFIG_NOSYSTEM:'1',GIT_OPTIONAL_LOCKS:'0',GIT_NO_LAZY_FETCH:'1'}
  for(const k of Object.keys(env)){
    if(/^(REX_|SSH_|LOREBIN_|CURRENT_GUIDE|PROPOSED_GUIDE|GIT_(?:DIR|WORK_TREE|INDEX_FILE|OBJECT_DIRECTORY|ALTERNATE_OBJECT_DIRECTORIES))/.test(k))delete env[k]
    if(/(KEY|TOKEN|SECRET|PASSWORD)$/.test(k)&&!(name==='sonnet'&&k.startsWith('ANTHROPIC_')))delete env[k]
  }
  const args=options(name,dir,env)
  if(name==='terra'){
    args[args.indexOf('--sandbox')+1]='workspace-write'
    args.push('--no-subagents')
  }else{
    args[args.indexOf('--tools')+1]='Bash'
    args[args.indexOf('--allowedTools')+1]='Bash(./lb:*)'
    args[args.indexOf('--max-turns')+1]='22'
  }
  const start=performance.now()
  const run=spawnSync('timeout',['-k','5',String(seconds),models[name][0],...args,question],
    {cwd:path.join(dir,'project'),env,encoding:'utf8',maxBuffer:64*1024*1024})
  const ms=Math.round(performance.now()-start)
  if(run.error)throw run.error
  fs.writeFileSync(path.join(dir,'events.jsonl'),run.stdout)
  fs.writeFileSync(path.join(dir,'stderr'),run.stderr)
  const timeout=run.status===124||run.status===137
  const lines=run.stdout.split('\n')
  if(timeout)lines.pop()
  const events=lines.filter(Boolean).map(JSON.parse)
  const {answer,calls,error,limit,...usage}=decode(name,events)
  const denied=events.filter(e=>e.type==='user').flatMap(e=>e.message.content)
    .filter(c=>c.is_error&&String(c.content).startsWith('Permission to use')).length
  const status=timeout?'timeout':limit?'turn_limit':run.status!==0||error||!usage.input||!answer?'error':'ok'
  return {status,ms,calls,denied,usage,answer}
}

async function trial(binary,out,job,text){
  const dir=path.join(out,key(job)),project=path.join(dir,'project')
  fs.mkdirSync(dir)
  fs.mkdirSync(project)
  fs.mkdirSync(path.join(dir,'tmp'))
  const fixture=await prepare(binary,project,job)
  const question=prompt(job,text)
  const before=state(project)
  write(path.join(dir,'before.json'),{fixture,before})
  fs.writeFileSync(path.join(dir,'prompt'),question)
  const response=launch(job.name,dir,question)
  const after=state(project)
  const trace=read(path.join(project,'trace')).trim().split('\n').filter(Boolean).map(JSON.parse)
  const row={...job,...response,prompt:hash(question),trace,after}
  write(path.join(dir,'result.json'),row)
  console.log(key(job),row.status,row.ms+'ms',row.usage.input,row.usage.output,trace.length,'CLI calls',row.denied,'denied')
  assert.notEqual(row.status,'error','Client error. Inspect private logs in '+dir)
}

async function run(binary,out,name,lane){
  process.umask(0o077)
  const list=jobs(name,lane)
  const skill=guides()
  const meta={name,lane,model:models[name][1],effort:'medium',seconds,protocol:protocol(),binary:hash(fs.readFileSync(binary)),
    client:execFileSync(models[name][0],['--version'],{encoding:'utf8'}).trim(),
    guides:{current:hash(skill.current),proposed:hash(skill.proposed)}}
  const manifest=path.join(out,name+'-'+lane+'.json')
  if(fs.existsSync(manifest))assert.deepEqual(JSON.parse(read(manifest)),meta)
  else write(manifest,meta)
  for(const job of list){
    assert.equal(protocol(),meta.protocol,'Runner changed')
    assert.equal(hash(fs.readFileSync(binary)),meta.binary)
    const result=path.join(out,key(job),'result.json')
    if(fs.existsSync(result)){
      const row=JSON.parse(read(result))
      assert.notEqual(row.status,'error')
      assert.equal(row.prompt,hash(prompt(job,skill[job.guide])))
    }else await trial(binary,out,job,skill[job.guide])
  }
}

if(require.main===module){
  const [binary,out,name,lane]=process.argv.slice(2)
  run(path.resolve(binary),path.resolve(out),name,Number(lane)).catch(err=>{console.error(err.message);process.exitCode=1})
}
module.exports={guides,jobs,key,protocol,seconds}
