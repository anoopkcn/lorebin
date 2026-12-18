const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const exec = require('node:util').promisify(require('node:child_process').execFile)
const {hash} = require('../../../benchmark/suite.cjs')
const {setup} = require('../corroboration/run.cjs')
const {crowded} = require('./selection.cjs')

function summary(samples){
  samples.sort((a,b)=>a-b)
  const pct=p=>Number(samples[Math.ceil(samples.length*p)-1].toFixed(3))
  return {n:samples.length,p50:pct(.50),p95:pct(.95)}
}

async function measure(home,bin){
  const f=crowded(1000)
  const id=f.reports[1].record.id
  f.reports[1].record.title='Quartz replay 8'
  setup(home,bin,f)
  const env={HOME:home,XDG_DATA_HOME:path.join(home,'data'),PATH:process.env.PATH}
  const run=(project,...args)=>exec(bin,['--root',path.join(home,project),...args],{env})
  async function read(samples){
    const start=performance.now()
    const {stdout}=await run('local','recall','--connected','quartz','--json','--limit','3')
    const elapsed=performance.now()-start
    const {matches,coverage,omitted}=JSON.parse(stdout).result
    assert.deepEqual(coverage.skipped,[])
    assert.equal(coverage.deferred,984)
    assert.equal(omitted,998)
    assert.equal(matches[0].role,'local')
    assert.equal(matches[1].record.id,f.reports[0].record.id)
    const m=matches[2]
    assert.equal(m.record.id,id)
    const value=m.content.observation.metrics[0].value
    assert([7,8].includes(value))
    assert.equal(m.record.title,'Quartz replay '+value)
    assert.match(m.record.revision,/^[0-9a-f]{64}$/)
    samples.push(elapsed)
    return value
  }
  const warm=[],rebuild=[],overlap=[],writes=[]
  for(let i=0;i<5;i++)await read([])
  for(let i=0;i<100;i++)await read(warm)
  for(let i=0;i<25;i++){
    fs.renameSync(path.join(home,'lab','.lorebin','cache'),path.join(home,'previous-'+i))
    await read(rebuild)
  }
  let fresh=0
  for(let i=0;i<100;i++){
    const expected=7+i%2
    const edit=async()=>{
      const start=performance.now()
      await run('lab','record','edit',id,'--title','Quartz replay '+expected,'--metric','accepted='+expected)
      writes.push(performance.now()-start)
    }
    const value=i%2?(await Promise.all([edit(),read(overlap)]))[1]:(await Promise.all([read(overlap),edit()]))[0]
    if(value===expected)fresh++
    assert.equal(await read([]),expected)
  }
  return {binary:hash(fs.readFileSync(bin)),warm:summary(warm),rebuild:summary(rebuild),overlap:summary(overlap),
    writes:summary(writes),newValueDuringRace:fresh,oldValueDuringRace:100-fresh,confirmedAfterWrite:100}
}

const home=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-updates-'))
measure(home,path.resolve(process.argv[2]||'zig-out/bin/lorebin')).then(data=>console.log(JSON.stringify(data,null,2)))
  .finally(()=>fs.rmSync(home,{recursive:true,force:true}))
