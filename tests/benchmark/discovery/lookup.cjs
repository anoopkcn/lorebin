const assert = require('node:assert/strict')
const path = require('node:path')
const {execFileSync} = require('node:child_process')

function lookup(config,query) {
  assert(typeof query==='string' && query.trim() && query.length<=300 && !/[\r\n]/.test(query))
  const {home,bin,project,command,owners}=config
  const env={HOME:home,XDG_DATA_HOME:path.join(home,'data'),PATH:process.env.PATH}
  const args=['--root',path.join(home,project),...command,'--json','--limit','3','--max-bytes','1200','--',query]
  const {matches,coverage}=JSON.parse(execFileSync(bin,args,{env,encoding:'utf8'})).result
  if(coverage)assert.equal(coverage.skipped.length,0)
  let bytes=0
  const hits=matches.map(m=>{
    for (const p of m.passages)bytes+=Buffer.byteLength(p.heading)+Buffer.byteLength(p.text)
    const source=m.project?owners[m.project.id]:project
    assert(source && (source===project || source!=='vault'))
    return {id:Number(m.record.id),project:source,title:m.record.title,text:m.passages.map(p=>p.text).join('\n')}
  })
  assert(bytes<=1200 && hits.length<=3)
  return {query,hits}
}

if(require.main===module) {
  assert.equal(process.argv.length,3)
  console.log(JSON.stringify(lookup(require('../access.json'),process.argv[2])))
}
module.exports=lookup
