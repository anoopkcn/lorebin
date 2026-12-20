const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {execFileSync,execFile} = require('node:child_process')
const execute=require('node:util').promisify(execFile)
const {tasks,families,sweep} = require('../transfer/cases.cjs')
const {hash} = require('../../../benchmark/suite.cjs')

async function exercise(bin,rounds) {
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-copies-'))
  const env={HOME:root,XDG_DATA_HOME:path.join(root,'data'),PATH:path.join(root,'empty')}
  const args=(name,...rest)=>['--root',path.join(root,name),...rest]
  const run=(name,...rest)=>execFileSync(bin,args(name,...rest),{env,encoding:'utf8'}).trim()
  const read=(name,...rest)=>JSON.parse(run(name,...rest,'--json')).result
  const init=name=>{
    const dir=path.join(root,name)
    fs.mkdirSync(dir)
    run(name,'project','--init')
    return fs.readFileSync(path.join(dir,'.lorebin','id'),'utf8').trim()
  }
  try {
    const source=init('source')
    const transfers=[]
    for(const [name,{family,release,workload,expected}] of Object.entries(tasks)){
      init(name)
      const title=family+' '+release+' '+families[family].parameter
      const original=sweep(family,release,families[family].source).best
      const id=run('source','add',title,'--metric','setting='+original,'--message',JSON.stringify(families[family].source))
      run(name,'project','--connect',source)
      const first=read(name,'recall','--connected',title).matches[0]
      assert.equal(first.role,'lead')
      assert.equal(first.project.id,source)
      assert.equal(first.record.id,id)
      const proposed=first.content.observation.metrics[0].value
      const trials=sweep(family,release,workload)
      const rejected=trials.results.find(t=>t.setting===proposed).cost===null
      assert.equal(trials.best,expected)
      const local=run(name,'add',title,'--source',source+'/'+id,'--metric','setting='+trials.best,
        '--metric','rejected='+Number(rejected),'--message',JSON.stringify(workload))
      run(name,'project','--disconnect',source)
      const later=read(name,'recall',title).matches[0]
      assert.equal(later.record.id,local)
      assert.deepEqual(later.sources,[source+'/'+id])
      const values=Object.fromEntries(later.content.observation.metrics.map(m=>[m.name,m.value]))
      assert.deepEqual(values,{setting:expected,rejected:Number(rejected)})
      transfers.push({name,proposed,local:values.setting,rejected})
    }
    const original=init('first')
    const id=run('first','add','Duration','--metric','seconds=12','--message','Initial run.')
    const get=name=>read(name,'show',id).record.revision
    const base=get('first')
    const other=path.join(root,'second')
    const secondMeta=path.join(other,'.lorebin')
    fs.mkdirSync(secondMeta,{recursive:true})
    fs.writeFileSync(path.join(secondMeta,'id'),original+'\n')
    fs.cpSync(path.join(root,'first','.lorebin','records'),path.join(secondMeta,'records'),{recursive:true})
    run('second','project','--init')
    assert.equal(get('second'),base)
    assert.equal(fs.readFileSync(path.join(secondMeta,'id'),'utf8').trim(),original)
    for(const [name,n] of [['first',18],['second',24]])run(name,'edit',id,'--revision',base,'--metric','seconds='+n)
    assert.notEqual(get('first'),get('second'))
    const untouched=get('second')
    for(let i=0;i<rounds;i++){
      const expected=get('first')
      const responses=await Promise.allSettled([0,1].map(side=>execute(bin,args('first','edit',id,'--revision',expected,
        '--metric','seconds='+(100+2*i+side)),{env})))
      assert.equal(responses.filter(r=>r.status==='fulfilled').length,1)
      assert.equal(responses.find(r=>r.status==='rejected').reason.code,5)
      const won=responses.findIndex(r=>r.status==='fulfilled')
      assert.equal(read('first','show',id).content.observation.metrics[0].value,100+2*i+won)
    }
    assert.equal(get('second'),untouched)
    return {binary:hash(fs.readFileSync(bin)),transfers,divergentCopies:2,concurrentEdits:rounds,staleRejected:rounds}
  } finally {
    fs.rmSync(root,{recursive:true,force:true})
  }
}

if(require.main===module)exercise(path.resolve(process.argv[2]||'zig-out/bin/lorebin'),50).then(r=>console.log(JSON.stringify(r,null,2)))
module.exports={exercise}
