const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {hash} = require('../../../benchmark/suite.cjs')
const {cases,notes,records,arms,jobs,peers,prompt} = require('./cases.cjs')
const lookup = require('./lookup.cjs')

const read=file=>fs.readFileSync(file,'utf8')
const write=(file,value)=>fs.writeFileSync(file,value,{flag:'wx'})
const save=(file,value)=>write(file,JSON.stringify(value,null,2)+'\n')
const wrapper=()=>read(path.join(__dirname,'lookup.cjs'))
const projects=[...Object.keys(cases),...peers,'vault']
const owners=Object.fromEntries(projects.map((key,i)=>['p-'+String(i+1).padStart(16,'0'),key]))
const plan=(commands=arms)=>hash(JSON.stringify({notes,owners,arms:commands,jobs,prompts:Object.keys(cases).map(prompt),
  rubric:Object.values(cases).map(({expected,required,gap})=>({expected,required,gap})),wrapper:wrapper()}))
const protocol=()=>hash(['run.cjs','fixture.cjs','lookup.cjs','cases.cjs','../sessions/client.cjs'].map(file=>read(path.join(__dirname,file))).join('\n'))

function config(home,bin,key,arm) {
  return {home,bin,project:key,command:arms[arm],owners}
}

function check(key,arm,packet) {
  assert(typeof packet.query==='string' && packet.query.trim() && packet.query.length<=300)
  const ids=packet.hits.map(n=>n.id)
  assert(ids.length<=3 && new Set(ids).size===ids.length)
  for(const n of packet.hits) {
    assert.deepEqual(n,records.get(n.id))
    assert(n.project===key || (arm!=='local' && peers.includes(n.project)))
  }
  return {query:packet.query,ids}
}

function create(home,bin) {
  fs.mkdirSync(home)
  const env={HOME:home,XDG_DATA_HOME:path.join(home,'data'),PATH:process.env.PATH}
  const run=(key,...args)=>execFileSync(bin,['--root',path.join(home,key),...args],{env,encoding:'utf8'})
  for(const [id,key] of Object.entries(owners)){
    const meta=path.join(home,key,'.lorebin')
    fs.mkdirSync(path.join(meta,'records'),{recursive:true})
    write(path.join(meta,'id'),id+'\n')
    for(const n of notes.filter(n=>n.project===key)){
      const dir=path.join(meta,'records',String(n.id).padStart(12,'0'))
      fs.mkdirSync(dir)
      const at=new Date(Date.UTC(2026,0,1)+n.id).toISOString()
      write(path.join(dir,'RECORD.md'),'# '+n.title+'\n\n- TYPE: note\n- CREATED: '+at+'\n\n'+n.text+'\n')
    }
    run(key,'project','--init')
    run(key,'sync')
    assert.equal(read(path.join(meta,'id')).trim(),id)
  }
  const idOf=key=>Object.keys(owners).find(id=>owners[id]===key)
  run('lab','project','--connect',idOf('vault'))
  for(const key of Object.keys(cases)){
    for(const peer of peers)run(key,'project','--connect',idOf(peer))
    const {enabled}=JSON.parse(run(key,'project','--connections','--json')).result
    assert.deepEqual(enabled.sort(),peers.map(idOf).sort())
    for(const arm of Object.keys(arms)){
      const packet=lookup(config(home,bin,key,arm),'Zinnia L9 request certification')
      check(key,arm,packet)
    }
  }
  const control=lookup(config(home,bin,'vault','local'),'Zinnia L9 request certification')
  assert.deepEqual(control.hits.map(n=>n.id),[93])
}

module.exports={read,write,save,config,plan,protocol,wrapper,create,check}
