const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {hash,digest} = require('../../../benchmark/suite.cjs')
const {names,fixture,groupByContent,groupByReceipt,audit} = require('./cases.cjs')

const projects=['local','lab','field','relay']
const projectId=key=>'p-'+String(projects.indexOf(key)+1).padStart(16,'0')
const ref=r=>projectId(r.project)+'/'+r.id
const local='000000000098'

function markdown(r) {
  const at=new Date(Date.UTC(2026,0,1)+Number(r.id)).toISOString()
  const meta=['# '+r.title,'','- TYPE: observation','- CREATED: '+at,'- SUBJECT: import.count','- WHEN: release='+(r.release||'r3'),'- METRIC: accepted='+r.accepted]
  if(r.origin)meta.push('- ORIGIN: '+ref(r.origin))
  if(r.source)meta.push('- SOURCE: '+ref(r.source))
  return [...meta,'',r.text,''].join('\n')
}

function files(f) {
  return [
    ['local',local,'# Quartz import requirement\n\n- TYPE: constraint\n- CREATED: 2026-01-01T00:00:00.000Z\n- VALUE: Require eight accepted rows.\n\nCompare repeated runs.\n'],
    ['relay','000000000099','# Investigate importer\n\n- TYPE: work\n- STATUS: OPEN\n- CREATED: 2026-01-01T00:00:00.000Z\n'],
    ...f.reports.map(({record})=>[record.project,record.id,markdown(record)])
  ]
}

function setup(home,bin,f) {
  const env={HOME:home,XDG_DATA_HOME:path.join(home,'data'),PATH:process.env.PATH}
  const run=(project,...args)=>execFileSync(bin,['--root',path.join(home,project),...args],{env,encoding:'utf8'}).trim()
  const entries=files(f)
  for(const [key,id,body] of entries){
    const dir=path.join(home,key,'.lorebin','records',id)
    fs.mkdirSync(dir,{recursive:true})
    fs.writeFileSync(path.join(dir,'RECORD.md'),body,{flag:'wx'})
  }
  for(const key of projects){
    const meta=path.join(home,key,'.lorebin')
    fs.mkdirSync(path.join(meta,'records'),{recursive:true})
    fs.writeFileSync(path.join(meta,'id'),projectId(key)+'\n')
    run(key,'project','--init')
    run(key,'sync')
    assert.equal(fs.readFileSync(path.join(meta,'id'),'utf8').trim(),projectId(key))
  }
  for(const key of projects.slice(1))run('local','project','--connect',projectId(key))
  const byId=new Map(f.reports.map(r=>[r.record.id,r]))
  function select(limit) {
    const query=f.reports.some(r=>r.record.release==='r2')?'quartz r3':'quartz'
    const {matches,coverage}=JSON.parse(run('local','recall','--connected',query,'--limit',String(limit),'--max-bytes','2400','--json')).result
    assert.equal(matches[0].record.id,local)
    assert.deepEqual(coverage.skipped,[])
    assert.equal(coverage.byte_limit_reached,false)
    assert.equal(coverage.deferred,0)
    return matches.slice(1).map(m=>{
      const report=byId.get(m.record.id)
      assert(report)
      const record=report.record
      assert.equal(m.project.id,projectId(record.project))
      assert.equal(m.record.title,record.title)
      assert.equal(m.conditions[0].value,record.release||'r3')
      assert.equal(m.content.observation.metrics[0].value,record.accepted)
      assert.equal(m.passages[0].text,record.text)
      return report
    })
  }
  return {corpus:digest(entries),select,run}
}

function measure(bin) {
  const root=fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-corroboration-'))
  try {
    const rows=names.map(name=>{
      const f=fixture(name)
      const {select,corpus}=setup(path.join(root,name),bin,f)
      const full=select(16)
      const limited=select(3)
      assert.deepEqual(limited,full.slice(0,2))
      const groups=groupByReceipt(f.reports)
      return {name,corpus,runs:f.events.length,reports:f.reports.length,
        ids:full.map(r=>Number(r.record.id)),limited:limited.map(r=>Number(r.record.id)),
        cli:audit(f,full),content:audit(f,groupByContent(f.reports)),receipt:audit(f,groups.visible),
        confirmed:groups.confirmed,unknown:groups.unknown,conflict:groups.conflict}
    })
    return {binary:hash(fs.readFileSync(bin)),rows}
  } finally {
    fs.rmSync(root,{recursive:true,force:true})
  }
}

function validate(rows) {
  assert.deepEqual(rows.map(r=>r.name),names)
  for(const row of rows) {
    const f=fixture(row.name)
    assert.equal(row.corpus,digest(files(f)))
    const selected=row.ids.map(i=>f.reports[i-1])
    assert.equal(new Set(row.ids).size,row.ids.length)
    assert.deepEqual(row.limited,row.ids.slice(0,2))
    assert.equal(row.runs,f.events.length)
    assert.equal(row.reports,f.reports.length)
    assert.deepEqual(row.cli,audit(f,selected))
    assert.deepEqual(row.content,audit(f,groupByContent(f.reports)))
    const g=groupByReceipt(f.reports)
    assert.deepEqual(row.receipt,audit(f,g.visible))
    for(const k of ['confirmed','unknown','conflict'])assert.equal(row[k],g[k])
  }
  assert.equal(rows.find(r=>r.name==='independent').corpus,rows.find(r=>r.name==='unmarkedCopy').corpus)
}

function display(rows) {
  validate(rows)
  console.table(rows.map(r=>({name:r.name,runs:r.runs,reports:r.reports,cli:r.cli.shown,lost:r.cli.lost,
    repeated:r.cli.repeated,byContent:r.content.shown,receipts:r.confirmed,unknown:r.unknown,conflict:r.conflict})))
}

if(require.main===module) {
  const [bin='zig-out/bin/lorebin',out]=process.argv.slice(2)
  const result=measure(path.resolve(bin))
  display(result.rows)
  if(out)fs.writeFileSync(out,JSON.stringify(result,null,2)+'\n',{flag:'wx'})
}
module.exports={measure,validate,files,setup}
