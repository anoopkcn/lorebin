const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const {projects} = require("../benchmark/offline/typed.cjs")
const {grade} = require("../benchmark/offline/trace.cjs")
const {writeProject,extractProject,projectCases} = require("../benchmark/offline/cases.cjs")
const {grade:gradeEvidence} = require("../benchmark/offline/score.cjs")
const {limit,maxBytes,checkResults} = require("../benchmark/offline/methods.cjs")
const {session} = require("./runner.cjs")

const kinds={fact:"claim",rule:"decision",task:"task",note:"observation"}

function convert(records, ids, sparse) {
  const items = new Map(records.map(r => [r.key, {
    id:ids.get(r.key), kind:kinds[r.type],
    title:r.title, text:r.text, approved:r.type==="rule", links:[]
  }]))
  function add(from,kind,to) {
    if(!from.links.some(l=>l.kind===kind && l.target===to.id)) from.links.push({kind,target:to.id})
  }
  for (const r of records) for (const [verb,other,property] of r.links) {
    const source=items.get(r.key), target=items.get(other)
    if (property==="supersedes") add(source,"supersedes",target)
    else if (verb==="requires") add(source,"requires",target)
    else if (["assumes","implements","extends"].includes(verb)) add(source,"depends_on",target)
    else if (verb==="supports") add(target,"evidence",source)
    else if (!sparse && ["mandates","informs","guides","governs","produces","prompts","explains"].includes(verb)) add(target,"depends_on",source)
    else if (!sparse && ["tests","assesses","qualifies","revisits"].includes(verb)) add(source,"depends_on",target)
  }
  return [...items.values()]
}

function readers(dir,proto,sparse) {
  const local=session(dir)
  local.lorebin("sync")
  const methods={
    current:[local,q=>local.read("recall","--local","--limit",String(limit),"--max-bytes",String(maxBytes),q)],
    context:[local,q=>local.read("context",q)],
    brief:[local,q=>local.read("recall","--brief",q)],
    prototype:[proto,proto.context]
  }
  if(sparse) methods.sparse=[sparse,sparse.context]
  const entries=Object.entries(methods)
  return (question,index)=>{
    const baseline={}
    const rows=(index%2 ? entries : entries.toReversed()).map(([method,[tool,ask]])=>{
      const answer=ask(question)
      const {matches,linked,weak,unmatched}=answer
      if(method==="context"||method==="current") baseline[method]={matches,linked,weak,unmatched}
      const results=tool===local
        ? matches.map(({record,passages})=>({id:record.id,title:record.title,passages:passages.map(p=>p.text)}))
        : matches.map(({id,title,text})=>({id,title,passages:[text]}))
      const ids=results.map(r=>r.id)
      if(linked) ids.push(...linked.map(m=>m.record.id))
      return {method,results,ids,warned:!ids.length||!!weak,...tool.calls.at(-1)}
    })
    assert.deepEqual(baseline.context,baseline.current)
    return rows
  }
}

function discovery(root, held) {
  const rows=[]
  for(const p of projects) {
    if(p.split==="held" && !held) continue
    const here=path.join(root,p.name)
    const dir=path.join(here,"current")
    const ids=writeProject(dir,p.records)
    const proto=session(path.join(here,"prototype")), sparse=session(path.join(here,"sparse"))
    proto.record({base:0,items:convert(p.records,ids)})
    sparse.record({base:0,items:convert(p.records,ids,true)})
    const ask=readers(dir,proto,sparse)
    for (const [index,q] of p.questions.entries()) {
      const needed=q.needs.map(k=>ids.get(k))
      const optional=q.optional?.map(k=>ids.get(k))
      for (const {results,...row} of ask(q.question,index)) {
        const scored=grade({needs:needed,optional},row.ids)
        rows.push({...row,project:p.name,index,split:p.split,kind:q.kind,needed,
          complete:needed.length ? scored.grade.complete : row.ids.length===0,
          extras:scored.returned-scored.hits})
      }
    }
  }
  return rows
}

function snapshot(dir) {
  const base=path.join(dir,".lorebin/records")
  return fs.readdirSync(base).sort().map(id=>{
    const lines=fs.readFileSync(path.join(base,id,"RECORD.md"),"utf8").split("\n")
    const title=lines[0].slice(2)
    let end=1
    while(end<lines.length && (!lines[end] || /^- [A-Z-]+: /.test(lines[end]))) end++
    const fields=lines.slice(1,end).filter(l=>l && !l.startsWith("- ACTION:"))
    const kind=kinds[fields.find(l=>l.startsWith("- TYPE: ")).slice(8)]
    const body=lines.slice(end).join("\n").split(/\n\s*\n/).filter(p=>!/^#+ [^\n]*$/.test(p))
    return {id,title,kind,approved:kind==="decision",text:[...body,fields.join("\n")].join("\n\n")}
  })
}

function evidence(root, held) {
  const dir=path.join(root,"history")
  extractProject(dir)
  const proto=session(path.join(root,"copy"))
  proto.record({base:0,items:snapshot(dir)})
  const ask=readers(dir,proto)
  const rows=[]
  for(const [index,entry] of projectCases().entries()) {
    if(entry.split==="held" && !held) continue
    for (const {results,...row} of ask(entry.question,index)) {
      checkResults(results)
      rows.push({...row,id:entry.id,split:entry.split,ids:results.map(r=>r.id),warned:!results.length||row.warned,...gradeEvidence(entry,results)})
    }
  }
  return rows
}

module.exports={discovery,evidence}
