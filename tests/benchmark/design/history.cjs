const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {getEncoding} = require('js-tiktoken')
const {hash,digest} = require('../../../benchmark/suite.cjs')
const {tasks,revision} = require('../project/cases.cjs')
const {records} = require('../project/fixture.cjs')
const {questions} = require('../project/lookup.cjs')

const newer='b0c80af40b962f9b6c32d908924fa12348565f14'
const bin=path.resolve(process.argv[2]||'zig-out/bin/lorebin')
const encoder=getEncoding('o200k_base')
const home=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-history-'))
const env={HOME:home,XDG_DATA_HOME:path.join(home,'data'),PATH:process.env.PATH}
const run=(project,...args)=>execFileSync(bin,['--root',path.join(home,project),...args],{env,encoding:'utf8'}).trim()

function setup(project,id,rev) {
  const dir=path.join(home,project)
  fs.mkdirSync(path.join(dir,'.lorebin'),{recursive:true})
  fs.writeFileSync(path.join(dir,'.lorebin','id'),id+'\n')
  if(rev){
    const input=execFileSync('git',['archive',rev,'.lorebin/records'],{maxBuffer:10e6})
    execFileSync('tar',['-xf','-'],{cwd:dir,input})
  }
  run(project,'project','--init')
  run(project,'sync')
  return records(dir)
}

function probe(project,connected,limit){
  const rows=[]
  for(const [key,task] of Object.entries(tasks)){
    if(!task.sources.length)continue
    for(const [kind,text] of Object.entries(questions(key))){
      const output=run(project,'recall',...(connected?['--connected']:[]),'--brief','--json','--limit',String(limit),'--max-bytes','2400','--',text)
      const {matches,coverage}=JSON.parse(output).result
      if(connected)assert.deepEqual(coverage.skipped,[])
      const ids=matches.map(m=>m.record.id)
      const hit=ids.findIndex(id=>task.sources.includes(id))+1
      const packet=matches.map(m=>[m.project?.id,m.record.id,m.record.revision,m.record.title,...m.passages.map(p=>p.text)].filter(Boolean).join('\n')).join('\n')
      rows.push({key,kind,hit,ids,tokens:encoder.encode(packet).length})
    }
  }
  const scores={}
  for(const kind of new Set(rows.map(r=>r.kind))){
    const subset=rows.filter(r=>r.kind===kind)
    scores[kind]={questions:subset.length,first:subset.filter(r=>r.hit===1).length,found:subset.filter(r=>r.hit).length,
      misses:subset.filter(r=>!r.hit).map(r=>r.key),meanTokens:Math.round(subset.reduce((s,r)=>s+r.tokens,0)/subset.length)}
  }
  return {scores,ranking:digest(rows.map(({key,kind,ids})=>[key,kind,ids]))}
}

try {
  const older=setup('older','p-0000000000000001',revision)
  assert.deepEqual(older,require('../project/lookup.json').fixture.records)
  const latest=setup('latest','p-0000000000000002',newer)
  setup('consumer','p-0000000000000003')
  run('consumer','project','--connect','p-0000000000000001')
  const local=probe('older',false,3)
  const single=probe('consumer',true,3)
  run('consumer','project','--connect','p-0000000000000002')
  const both=probe('consumer',true,3)
  const extended=probe('consumer',true,8)
  const query='verification explicit inputs changed'
  const followup=JSON.parse(run('consumer','recall','--connected','--json',query)).result.matches
  const followupRank=followup.findIndex(m=>tasks.inputs.sources.includes(m.record.id))+1
  const data={binary:hash(fs.readFileSync(bin)),revision,newer,older,latest,local,single,both,extended,query,followupRank}
  console.log(JSON.stringify(data,null,2))
} finally {
  fs.rmSync(home,{recursive:true,force:true})
}
