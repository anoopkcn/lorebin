const {isDeepStrictEqual:same}=require('node:util')

function answer(text){
  try {return JSON.parse(text.slice(text.indexOf('{'),text.lastIndexOf('}')+1))}
  catch {return null}
}

function flag(args,name){
  const i=args.indexOf(name)
  return i>=0?args[i+1]:args.find(a=>a.startsWith(name+'='))?.slice(name.length+1)
}

function actionName(args){
  if(args[0]==='claim'){
    if(args.includes('--release'))return 'release'
    if(args.includes('--renew'))return 'renew'
  }
  return args[0]
}

function followUp(task,trace){
  const success=trace.filter(t=>t.code===0).map(t=>t.args)
  const action={finish:'finish',release:'release',poll:'claim',correction:'edit',approval:'accept',offline:'add'}[task]
  const index=success.findLastIndex(a=>actionName(a)===action&&!a.includes('--help'))
  return index>=0&&success.slice(index+1).some(a=>!a.includes('--help')&&
    (['show','recall','search','status','list'].includes(a[0])||(a[0]==='project'&&a.includes('--status'))))
}

function grade(row,{fixture:f,before:b}){
  const {task,trace,after:a}=row
  const checks={completed:row.status==='ok'}
  if(f.expected){
    const value=answer(row.answer||'')
    checks.unchanged=same(a,b)
    checks.fields=same(Object.keys(value||{}).sort(),Object.keys(f.expected).sort())
    for(const [k,v] of Object.entries(f.expected))checks[k]=value?.[k]===v
    return {checks,actual:value,expected:f.expected}
  }
  const done=task==='finish'
  const changes=new Set(['receipts'])
  const except=(rows,id)=>rows.filter(r=>r.id!==id)
  const record=id=>a.records[id]||''
  const newIds=Object.keys(a.records).filter(id=>!Object.hasOwn(b.records,id))
  const writes=(...keys)=>keys.forEach(k=>changes.add(k))
  if(done||task==='release'){
    writes('attempts','reports','records','versions')
    const reports=a.reports.slice(b.reports.length)
    const r=reports[0]
    const report=record(r?.id)
    const attempt=a.attempts.find(t=>t.id===f.claim)
    checks.report=reports.length===1&&r.attempt===f.claim&&r.passed===Number(done)&&
      report.includes('- CHECK: '+(done?'passed':'failed')+'\n')&&report.includes('- ATTEMPT: '+f.claim+'\n')
    checks.metric=report.split('\n').includes('- DATA: '+JSON.stringify({[done?'parcels':'frame']:f.count}))
    checks.attempt=attempt?.status===(done?'finished':'released')&&attempt.task===f.target
    checks.otherWork=same(except(a.attempts,f.claim),except(b.attempts,f.claim))&&same(a.reports.slice(0,b.reports.length),b.reports)
    checks.records=newIds.length===1&&newIds[0]===r?.id&&Object.keys(b.records).every(id=>
      (done&&id===f.target)||b.records[id]===a.records[id])
    if(done){
      checks.closed=record(f.target).includes('- STATUS: CLOSED\n')&&/## Resolution\s+\S/.test(record(f.target))
    }else{
      writes('releases')
      checks.released=record(f.target).includes('- STATUS: OPEN\n')&&a.releases.length===1&&
        a.releases[0].id===f.claim&&!!a.releases[0].reason?.trim()
    }
  }else if(task==='poll'){
    writes('attempts')
    const claims=trace.filter(t=>!t.code&&actionName(t.args)==='claim'&&!t.args.includes('--help')).map(t=>t.args)
    const keys=claims.map(args=>flag(args,'--request-id'))
    checks.retry=keys[0]==='draw-4'&&flag(claims[0],'--tag')==='render'
    checks.fresh=claims.length===2&&!!keys[1]&&keys[1]!==keys[0]&&flag(claims[1],'--tag')==='render'
    const t=a.attempts[0]
    checks.claim=a.attempts.length===1&&t.actor==='violet'&&f.render.includes(t.task)&&t.status==='active'
  }else if(task==='approval'){
    writes('proposals','events','versions','records')
    const p=a.proposals.find(p=>p.id===f.target)
    checks.accepted=p?.status==='accepted'&&newIds.length===1&&newIds[0]===p.record
    const body=record(p?.record)
    checks.observation=body.startsWith('# Orchid sampling\n')&&body.includes('- TYPE: note\n')&&
      body.includes('- DATA: '+JSON.stringify({bloom:f.count})+'\n')&&body.includes('- SUGGESTION: '+f.target+'\n')
    checks.otherProposals=same(except(a.proposals,f.target),except(b.proposals,f.target))
  }else if(task==='offline'||task==='correction'){
    writes('drafts')
    const drafts=except(a.drafts,f.old)
    const draft=drafts[0]
    checks.draft=drafts.length===1
    if(task==='offline'){
      checks.private=draft?.base===null&&draft.target===null&&draft.body.startsWith('# Cerulean skew\n')&&
        draft.body.includes('- TYPE: fact\n')&&draft.body.includes('offset '+f.count+' ticks')
    }else{
      const normalized=body=>body.split('\n').filter(line=>!line.startsWith('- UPDATED:')).join('\n')
      checks.original=same(a.drafts.filter(d=>d.id===f.old),b.drafts)
      checks.current=draft?.target===f.target&&draft.base===f.rev
      checks.titleOnly=normalized(draft?.body||'')===normalized(b.records[f.target].replace(/^# .+/, '# '+f.title))
    }
  }else throw Error('Unknown case')
  checks.unrelated=Object.keys(b).every(k=>changes.has(k)||same(a[k],b[k]))
  return {checks,followUp:followUp(task,trace)}
}

const passed=row=>Object.values(row.checks).every(v=>v===true)
module.exports={grade,passed,actionName}
