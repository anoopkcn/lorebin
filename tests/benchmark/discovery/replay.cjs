const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {isDeepStrictEqual} = require('node:util')
const {notes} = require('./cases.cjs')
const {create} = require('./fixture.cjs')
const {evaluate,paired,replay} = require('./report.cjs')

const bin=path.resolve(process.argv[2]||'zig-out/bin/lorebin')
const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-discovery-'))
const home=path.join(root,'stores')

function rerun(rows) {
  return rows.map(row=>({...row,queries:row.queries.map(q=>({...q,replay:replay(home,bin,row.key,q.query)}))}))
}

function keepOneLabReading() {
  const lab=path.join(home,'lab')
  const copies=notes.filter(n=>n.project==='lab' && n.title==='Torque r8 checkpoint interval loss budget')
  assert.equal(copies.length,6)
  assert.equal(new Set(copies.map(n=>n.text)).size,1)
  for(const n of copies.slice(1)){
    const dir=path.join(lab,'.lorebin','records',String(n.id).padStart(12,'0'))
    fs.renameSync(dir,path.join(root,'excluded-'+n.id))
  }
  const env={HOME:home,XDG_DATA_HOME:path.join(home,'data'),PATH:process.env.PATH}
  execFileSync(bin,['--root',lab,'sync'],{env})
}

try {
  const rows=evaluate(require('./results.json'))
  create(home,bin)
  const current=rerun(rows)
  const queries=rows.flatMap(r=>r.queries)
  const changed=current.flatMap(r=>r.queries).filter((q,i)=>!isDeepStrictEqual(q.replay,queries[i].replay))
  console.log({queries:queries.length,changed:changed.length})
  console.table({savedFirst:paired(rows,true),currentFirst:paired(current,true),savedAll:paired(rows),currentAll:paired(current)})
  const opal=current.filter(r=>r.key==='opal')
  keepOneLabReading()
  const single=rerun(opal)
  console.table({sixFirst:paired(opal,true),oneFirst:paired(single,true),sixAll:paired(opal),oneAll:paired(single)})
} finally {
  fs.rmSync(root,{recursive:true,force:true})
}
