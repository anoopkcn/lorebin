const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {spawnSync} = require('node:child_process')
const {DatabaseSync} = require('node:sqlite')
const {hash} = require('../../../benchmark/suite.cjs')

const initial='# Finish import\n\n- TYPE: task\n- STATUS: OPEN\n- CREATED: 2026-01-01T00:00:00.000Z\n'
const desired=initial.replace('OPEN','CLOSED')+'\n## Resolution\n\nEight rows imported.\n'
const changed=initial+'\n## Progress\n\nInvestigate another input.\n'
const target=dir=>path.join(dir,'RECORD.md')
const open=dir=>new DatabaseSync(path.join(dir,'queue.sqlite'))

function materialize(dir,stop){
  const db=open(dir)
  try {
    db.exec('BEGIN IMMEDIATE')
    const row=db.prepare('SELECT * FROM work').get()
    if(row.phase==='closed')return row.receipt
    assert.equal(row.phase,'pending')
    const file=target(dir)
    const actual=hash(fs.readFileSync(file))
    if(actual!==hash(row.body)){
      if(actual!==row.base)return 'conflict'
      const tmp=file+'.writing'
      fs.writeFileSync(tmp,row.body,{flush:true})
      if(stop==='temporary')process.exit(86)
      fs.renameSync(tmp,file)
      if(stop==='rename')process.exit(86)
    }
    const receipt=hash(row.body)
    db.prepare("UPDATE work SET phase='closed',receipt=? WHERE phase='pending'").run(receipt)
    db.exec('COMMIT')
    if(stop==='receipt')process.exit(86)
    return receipt
  } finally {
    db.close()
  }
}

function interrupt(dir,stop){
  const db=open(dir)
  db.exec("BEGIN IMMEDIATE; CREATE TABLE work(phase TEXT,base TEXT,body TEXT,receipt TEXT)")
  db.prepare("INSERT INTO work VALUES ('pending',?,?,NULL)").run(hash(initial),desired)
  db.exec('COMMIT')
  if(stop==='intent')process.exit(86)
  db.close()
  materialize(dir,stop)
}

function exercise(){
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-recovery-'))
  try {
    for(const stop of ['intent','temporary','rename','receipt','conflict']){
      const dir=path.join(root,stop)
      fs.mkdirSync(dir)
      fs.writeFileSync(target(dir),initial)
      const child=spawnSync(process.execPath,[__filename,dir,stop==='conflict'?'intent':stop])
      assert.equal(child.status,86,child.stderr.toString())
      const db=open(dir)
      try {
        const phase=db.prepare('SELECT phase FROM work').get().phase
        assert.equal(phase,stop==='receipt'?'closed':'pending')
        assert.equal(db.prepare("UPDATE work SET phase='claimed' WHERE phase='available'").run().changes,0)
      } finally {
        db.close()
      }
      if(stop==='conflict'){
        fs.writeFileSync(target(dir),changed)
        assert.equal(materialize(dir),'conflict')
        assert.equal(fs.readFileSync(target(dir),'utf8'),changed)
      } else {
        assert.equal(materialize(dir),hash(desired))
        assert.equal(materialize(dir),hash(desired))
        assert.equal(fs.readFileSync(target(dir),'utf8'),desired)
      }
    }
    return {recovered:4,conflictsPreserved:1}
  } finally {
    fs.rmSync(root,{recursive:true,force:true})
  }
}

if(require.main===module){
  if(process.argv.length===4)interrupt(process.argv[2],process.argv[3])
  else console.log(JSON.stringify(exercise()))
}
module.exports={exercise}
