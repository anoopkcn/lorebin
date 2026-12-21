const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {execFileSync} = require('node:child_process')

const bin=path.resolve(process.argv[2]||'zig-out/bin/lorebin')
const importer=path.resolve(__dirname,'../import.cjs')
const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-scale-'))

function prepare(projects) {
  const home=path.join(root,String(projects))
  const env={...process.env,HOME:home,XDG_DATA_HOME:path.join(home,'data'),MEMORY_TARGET:bin}
  for(const name of ['GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE'])delete env[name]
  const run=(...args)=>execFileSync(bin,args,{cwd:path.join(home,'0','project'),env,encoding:'utf8'}).trim()
  const count=1000/projects
  let owner
  for(let i=0;i<projects;i++){
    const cwd=path.join(home,String(i))
    fs.mkdirSync(cwd,{recursive:true})
    const events=Array.from({length:count},(_,j)=>{
      const n=i*count+j
      return {source:j+1,text:n===999?'Silverfin completed the ledger import in 40 seconds.':'Sample '+n+' completed the unrelated check in '+(n+1)+' seconds.'}
    })
    execFileSync(process.execPath,[importer],{cwd,env,input:JSON.stringify({op:'put',mode:'rank',events})})
    owner=fs.readFileSync(path.join(cwd,'project','.lorebin/id'),'utf8').trim()
    if(i)run('project','--connect',owner)
  }
  assert.equal(JSON.parse(run('project','--connections','--json')).result.enabled.length,projects-1)
  return {projects,run,count,owner,samples:{recall:[],search:[]}}
}

function measure({projects,run,count,owner,samples},mode,warmup) {
  const before=performance.now()
  const view=mode==='search'?['--broad','--titles']:['--brief']
  const out=run('recall','--connected',...view,'--limit','3','--json','silverfin')
  const elapsed=performance.now()-before
  const {matches,coverage}=JSON.parse(out).result
  assert.equal(matches.length,1)
  const hit=matches[0]
  if(mode==='search'){
    assert.equal(Number(hit.id),count)
    assert.equal(hit.project,projects===1?null:owner)
  }else{
    assert.equal(coverage.searched.length,projects)
    assert.equal(Number(hit.record.id),count)
    assert.equal(hit.project.id,owner)
    assert.equal(hit.role,projects===1?'local':'lead')
  }
  if(!warmup)samples[mode].push(elapsed)
}

try {
  const fixtures=[1,10,100].map(prepare)
  for(let round=0;round<105;round++){
    for(let i=0;i<fixtures.length;i++){
      const fixture=fixtures[(round+i)%fixtures.length]
      for(const mode of round%2?['recall','search']:['search','recall'])measure(fixture,mode,round<5)
    }
  }
  const results=[]
  for(const {projects,samples} of fixtures) {
    for(const [mode,ms] of Object.entries(samples)){
      ms.sort((a,b)=>a-b)
      const pct=p=>Number(ms[Math.ceil(ms.length*p)-1].toFixed(3))
      results.push({projects,mode,records:1000,n:ms.length,p50:pct(.50),p95:pct(.95),p99:pct(.99)})
    }
  }
  console.log(JSON.stringify(results,null,2))
} finally {
  fs.rmSync(root,{recursive:true,force:true})
}
