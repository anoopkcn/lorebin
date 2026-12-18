const assert = require('node:assert/strict')
const {DatabaseSync} = require('node:sqlite')

function execute(drop) {
  const db=new DatabaseSync(':memory:')
  try {
    db.exec('CREATE TABLE readings(id INTEGER PRIMARY KEY)')
    const insert=db.prepare('INSERT OR IGNORE INTO readings VALUES (?)')
    for(let i=1;i<=8;i++)insert.run(drop && i===8?7:i)
    return db.prepare('SELECT count(*) AS accepted FROM readings').get().accepted
  } finally {
    db.close()
  }
}

function fixture(name) {
  const events=[],reports=[]
  const run=(issuer,drop=false)=>{
    const sequence=events.filter(e=>e.issuer===issuer).length+1
    const event={issuer,sequence,accepted:execute(drop)}
    events.push(event)
    return event
  }
  const report=(project,event,extra={})=>{
    const id=String(reports.length+1).padStart(12,'0')
    const record={id,project,title:'Quartz import',text:'Eight input rows were submitted.',accepted:event.accepted,...extra}
    reports.push({record,event,receipt:[event.issuer,event.sequence]})
    return record
  }
  const first=run('east')
  const original=report('lab',first)
  switch(name) {
    case 'direct':
      report('field',first,{origin:original})
      break
    case 'reworded':
      report('field',first,{origin:original,text:'The Quartz job received eight rows.'})
      break
    case 'chain': {
      const copy=report('field',first,{origin:original})
      report('relay',first,{origin:copy})
      break
    }
    case 'unmarkedCopy':
      report('field',first)
      break
    case 'independent':
      report('field',run('west'))
      break
    case 'reproduction':
      report('field',run('east'),{source:original})
      break
    case 'sameTask':
    case 'differentResults': {
      const task={project:'relay',id:'000000000099'}
      original.origin=task
      report('field',run('west',name==='differentResults'),{origin:task})
      break
    }
    case 'transcription':
      report('field',first,{origin:original,accepted:7})
      break
    case 'unattributed':
      report('field',run('west'))
      for(const r of reports)r.receipt=null
      break
    case 'crowded':
      for(let i=0;i<5;i++)report('lab',first)
      report('lab',run('east'),{title:'Quartz replay'})
      break
    case 'lateCopies':
      report('lab',run('east'),{title:'Quartz replay'})
      for(let i=0;i<5;i++)report('lab',first)
      break
    case 'competingVersions':
      original.title='Quartz import r3'
      report('lab',run('east'),{title:'Quartz import r2',release:'r2'})
      report('lab',run('west'),{title:original.title})
      break
    default: throw new Error('Unknown fixture '+name)
  }
  return {events,reports}
}

const names=['direct','reworded','chain','unmarkedCopy','independent','reproduction','sameTask','differentResults','transcription','unattributed','crowded','lateCopies','competingVersions']

function groupByContent(reports) {
  const groups=new Map()
  for(const r of reports) {
    const {title,text,accepted,release='r3'}=r.record
    const key=JSON.stringify([title,text,accepted,release])
    if(!groups.has(key))groups.set(key,r)
  }
  return [...groups.values()]
}

function groupByReceipt(reports) {
  const values=new Map(),visible=[]
  let unknown=0,conflict=false
  for(const r of reports) {
    if(!r.receipt) {
      unknown++
      visible.push(r)
      continue
    }
    const key=JSON.stringify(r.receipt)
    const prior=values.get(key)??new Set()
    if(prior.has(r.record.accepted))continue
    if(prior.size)conflict=true
    prior.add(r.record.accepted)
    values.set(key,prior)
    visible.push(r)
  }
  return {visible,confirmed:values.size,unknown,conflict}
}

function audit(f,selected) {
  assert(selected.every(r=>f.reports.includes(r)))
  const observations=items=>new Set(items.map(r=>[f.events.indexOf(r.event),r.record.accepted].join('/')))
  const present=observations(selected).size
  return {shown:selected.length,lost:observations(f.reports).size-present,repeated:selected.length-present}
}

module.exports={names,fixture,groupByContent,groupByReceipt,audit}
