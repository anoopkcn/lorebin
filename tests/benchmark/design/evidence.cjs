const {DatabaseSync} = require('node:sqlite')
const {digest} = require('../../../benchmark/suite.cjs')

function duration(rows,target){
  const endpoints={started:new Map(),restored:new Map()}
  let missing=false
  for(const row of rows){
    if(['project','run','subject','producer'].some(k=>row[k]!==target[k]))continue
    const values=endpoints[row.role]
    if(!values)continue
    const ms=row.unit==='utc_s'?row.value*1000:row.unit==='utc_ms'?row.value:NaN
    if(!row.event || !Number.isSafeInteger(ms)){
      missing=true
      continue
    }
    if(values.has(row.event) && values.get(row.event)!==ms)return 'conflict'
    values.set(row.event,ms)
  }
  if(missing || Object.values(endpoints).some(values=>values.size!==1))return 'unknown'
  const elapsed=[...endpoints.restored.values()][0]-[...endpoints.started.values()][0]
  return Number.isSafeInteger(elapsed) && elapsed>=0?elapsed/1000:'unknown'
}

function publish(rows,grant,now){
  const key=row=>row.project+'/'+row.id
  const byId=new Map(rows.map(row=>[key(row),row]))
  function allowed(ref,path){
    const row=byId.get(key(ref))
    if(!row || row.revision!==ref.revision || path.has(row) || !grant.projects.includes(row.project))return false
    return row.requires.every(input=>allowed(input,new Set([...path,row])))
  }
  const visible=rows.filter(row=>allowed(row,new Set()))
  const snapshot={principal:grant.principal,version:grant.version,expires:now+grant.offlineSeconds,visible}
  return {...snapshot,digest:digest(snapshot)}
}

function offline(cached,principal,version,now) {
  const {digest:checksum,...snapshot}=cached
  if(digest(snapshot)!==checksum || principal!==snapshot.principal || version!==snapshot.version || now>=snapshot.expires)return []
  return snapshot.visible
}

function ranks(){
  const db=new DatabaseSync(':memory:')
  try {
    db.exec("CREATE VIRTUAL TABLE pool USING fts5(scope, body); CREATE VIRTUAL TABLE permitted USING fts5(scope, body)")
    const insert=db.prepare('INSERT INTO pool(rowid,scope,body) VALUES (?,?,?)')
    insert.run(1,'local','restore database')
    insert.run(2,'local','backup database')
    db.exec('INSERT INTO permitted(rowid,scope,body) SELECT rowid,scope,body FROM pool')
    const first=table=>db.prepare('SELECT rowid FROM '+table+' WHERE '+table+' MATCH ? ORDER BY rank,rowid LIMIT 1').get('scope:local AND body:(restore OR backup)').rowid
    return ['backup','restore'].map(term=>{
      db.exec("DELETE FROM pool WHERE scope='hidden'")
      for(let i=0;i<100;i++)insert.run(10+i,'hidden',term+' database')
      return {term,filtered:first('pool'),isolated:first('permitted')}
    })
  } finally {
    db.close()
  }
}

module.exports={duration,publish,offline,ranks}
