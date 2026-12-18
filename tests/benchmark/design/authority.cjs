const {DatabaseSync} = require('node:sqlite')
const {digest} = require('../../../benchmark/suite.cjs')

class Rejected extends Error {}
function requireState(ok,reason) {
  if(!ok)throw new Rejected(reason)
}

function open(file){
  const db=new DatabaseSync(file,{timeout:5000})
  db.exec(`
    CREATE TABLE IF NOT EXISTS project(generation TEXT,sequence INTEGER);
    INSERT INTO project SELECT 'initial',0 WHERE NOT EXISTS (SELECT 1 FROM project);
    CREATE TABLE IF NOT EXISTS work(id TEXT PRIMARY KEY,worker TEXT,fence INTEGER DEFAULT 0,until INTEGER,done INTEGER DEFAULT 0);
    CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY,task TEXT,fence INTEGER,value TEXT);
    CREATE TABLE IF NOT EXISTS drafts(id TEXT PRIMARY KEY,body TEXT,revision INTEGER);
    CREATE TABLE IF NOT EXISTS receipts(generation TEXT,actor TEXT,key TEXT,request TEXT,response TEXT,PRIMARY KEY(generation,actor,key));
  `)
  return db
}

function transaction(db,fn){
  db.exec('BEGIN IMMEDIATE')
  try {
    const result=fn()
    db.exec('COMMIT')
    return result
  } catch(e) {
    db.exec('ROLLBACK')
    throw e
  }
}

function restore(db,generation){
  transaction(db,()=>{
    db.prepare('UPDATE project SET generation=?,sequence=0').run(generation)
    db.exec('UPDATE work SET worker=NULL,until=NULL WHERE done=0')
  })
}

function snapshot(db){
  return transaction(db,()=>{
    const project=db.prepare('SELECT * FROM project').get()
    const rows={}
    for(const table of ['work','reports','drafts'])rows[table]=db.prepare('SELECT * FROM '+table+' ORDER BY id').all()
    return {...project,...rows,digest:digest([project,rows])}
  })
}

function change(db,now,actor,r) {
  const {op,id}=r
  if(op==='add'){
    requireState(actor==='owner','denied')
    requireState(db.prepare('INSERT OR IGNORE INTO work(id) VALUES (?)').run(id).changes,'exists')
    return {id}
  }
  if(op==='submit'){
    const previous=db.prepare('SELECT revision FROM drafts WHERE id=?').get(id)?.revision||0
    requireState(previous===r.base,'conflict')
    db.prepare('INSERT OR REPLACE INTO drafts VALUES (?,?,?)').run(id,r.body,previous+1)
    return {id,revision:previous+1}
  }
  if(op==='claim'){
    const row=db.prepare('SELECT id,fence FROM work WHERE done=0 AND (worker IS NULL OR until<=?) ORDER BY id LIMIT 1').get(now)
    if(!row)return {empty:true}
    const until=now+30,fence=row.fence+1
    db.prepare('UPDATE work SET worker=?,fence=?,until=? WHERE id=?').run(actor,fence,until,row.id)
    return {id:row.id,fence,until}
  }
  const task=db.prepare('SELECT * FROM work WHERE id=?').get(id)
  requireState(task && !task.done && task.worker===actor && r.fence===task.fence && now<task.until,'stale')
  if(op==='renew'){
    db.prepare('UPDATE work SET until=? WHERE id=?').run(now+30,id)
    return {until:now+30}
  }
  if(op==='report'){
    const inserted=db.prepare('INSERT OR IGNORE INTO reports VALUES (?,?,?,?)').run(r.record,id,r.fence,r.value)
    requireState(inserted.changes,'exists')
    return {record:r.record}
  }
  requireState(op==='finish','unsupported')
  const result=db.prepare('SELECT value FROM reports WHERE id=? AND task=? AND fence=?').get(r.record,id,r.fence)
  requireState(result?.value==='8','check_failed')
  db.prepare('UPDATE work SET done=1 WHERE id=?').run(id)
  return {id,done:true}
}

function apply(db,now,actor,r){
  requireState(['owner','east','west'].includes(actor),'denied')
  return transaction(db,()=>{
    const {generation,sequence}=db.prepare('SELECT * FROM project').get()
    requireState(generation===r.generation,'generation')
    requireState(typeof r.key==='string' && r.key.length,'key')
    const key=[generation,actor,r.key]
    const existing=db.prepare('SELECT request,response FROM receipts WHERE generation=? AND actor=? AND key=?').get(...key)
    const request=digest(r)
    if(existing){
      requireState(existing.request===request,'key_reused')
      return JSON.parse(existing.response)
    }
    const result=change(db,now,actor,r)
    if(!result.empty)db.exec('UPDATE project SET sequence=sequence+1')
    const response={generation,sequence:sequence+Number(!result.empty),...result}
    db.prepare('INSERT INTO receipts VALUES (?,?,?,?,?)').run(...key,request,JSON.stringify(response))
    return response
  })
}

module.exports={open,restore,apply,snapshot,Rejected}
