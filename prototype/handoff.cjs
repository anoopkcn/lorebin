const assert=require("node:assert/strict")
const fs=require("node:fs")
const path=require("node:path")
const {createHash}=require("node:crypto")
const {execFileSync}=require("node:child_process")
const {session,previous}=require("./runner.cjs")

const cases = {
  clean:"continue", unrelated:"continue", edited:"retest", deleted:"retest",
  driver:"retest", unknown:"check environment", prerequisite:"wait", revised:"review",
  conflicting:"review", contrary:"review", additional:"review", elsewhere:"continue"
}
const source="import.cjs"
const task="import-tail"
const title="CSV importer drops the last row"
const fileHash=dir=>{
  const file=path.join(dir,source)
  return fs.existsSync(file)?createHash("sha256").update(fs.readFileSync(file)).digest("hex"):null
}
const attempted="Buffer expansion did not help."
const progress="Fixed the final row. Seven rows passed."
const rule={id:"cap",kind:"decision",subject:"csv.limit",files:[source],approved:true,title:"Use seven rows",text:"Process at most seven rows."}
const fact={id:"fit",kind:"claim",title:"Seven rows fit into memory",conditions:["driver=2"]}
const assigned=(next,blocked)=>({id:task,kind:"task",title,files:[source],conditions:["driver=2"],
  links:[{kind:"depends_on",target:rule.id},...(blocked?[{kind:"requires",target:"permit"}]:[])],
  checkpoint:{progress,attempts:attempted,next,checks:["passed: seven rows"]}})

function reproduce(dir) {
  const file=path.join(dir,source)
  const test='const csv=Array.from({length:7},(_,i)=>i+",value").join("\\n")\nprocess.stdout.write(String(csv.split("\\n").slice(0,-1).length))\n'
  const run=()=>execFileSync(process.execPath,[file],{encoding:"utf8"})
  fs.writeFileSync(file,test)
  assert.equal(run(),"6")
  const fixed=test.replace(".slice(0,-1)",".filter(Boolean)")
  fs.writeFileSync(file,fixed)
  assert.equal(run(),"7")
  return fixed
}

function write({dir,method,scenario,next},fixed) {
  const {lorebin,record,calls}=session(dir)
  fs.writeFileSync(path.join(dir,source),fixed)
  const blocked=scenario==="prerequisite"
  const permit={id:"permit",kind:"task",title:"Get import authorization"}
  if(method==="current") lorebin("project","--init")
  calls.length=0
  const start=performance.now()
  if(method==="current") {
    lorebin("add",fact.title,"--slug","fit","--type","fact","--context","driver=2")
    lorebin("add",rule.title,"--type","rule","--slug","cap","--subject",rule.subject,"--data",'{"rows":7}',"--file",source,"--link","fit")
    if(blocked) lorebin("add",permit.title,"--slug","permit")
    lorebin("add",title,"--slug",task,"--link","cap","--file",source,"--verified","now","--dependency","driver=2",
      "--next",next,"--message","## Attempts\n\n"+attempted+"\n\n## Progress\n\n"+progress,...(blocked?["--requires","permit"]:[]))
  }
  if(method.startsWith("markdown")) {
    fs.writeFileSync(path.join(dir,"HANDOFF.md"),[
      "# "+title, "",progress,attempted,"","Next: "+next,"Check: passed, seven rows.",
      "Decision: "+rule.text,"Assumption: "+fact.title+".",
      "Driver: 2","File: "+source,"SHA256: "+fileHash(dir),
      "Pending: "+(blocked?permit.title:"none")
    ].join("\n")+"\n")
    calls.push({bytes:0})
  }
  if(method==="prototype") {
    const cap={...rule,links:[{kind:"depends_on",target:"fit"}]}
    record({base:0,question:title,items:[fact,cap,...(blocked?[permit]:[]),assigned(next,blocked)]})
  }
  return {writeCalls:calls.length,writeMs:performance.now()-start}
}

function interrupt(dir,method,scenario) {
  const {lorebin,record}=session(dir)
  if(scenario==="edited") fs.appendFileSync(path.join(dir,source),"process.exitCode = 1\n")
  if(scenario==="deleted") fs.unlinkSync(path.join(dir,source))
  if(scenario==="unrelated") fs.writeFileSync(path.join(dir,"other.cjs"),"void 0\n")
  if(["conflicting","revised","additional","elsewhere"].includes(scenario)) {
    const replaces=scenario==="revised"
    const subject=["additional","elsewhere"].includes(scenario)?"csv.review":rule.subject
    const scope=scenario==="elsewhere"?"other.cjs":source
    if(scope!==source) fs.writeFileSync(path.join(dir,scope),"void 0\n")
    const name=subject==="csv.review"?"Obtain approval before integration":"Use four rows"
    if(method==="current") lorebin("add",name,"--type","rule","--subject",subject,"--data",'{"rows":4}',"--file",scope,...(replaces?["--supersedes","cap"]:[]))
    if(method==="prototype") record({base:1,items:[{...rule,id:"new-rule",subject,files:[scope],title:name,text:name,links:replaces?[{kind:"supersedes",target:"cap"}]:[]}]})
    if(method==="markdown-updated") fs.appendFileSync(path.join(dir,"HANDOFF.md"),"Decision added for: "+scope+"\n"+name+"\n")
  }
  if(scenario==="contrary") {
    const name="Seven rows now exceed memory"
    if(method==="markdown-updated") fs.appendFileSync(path.join(dir,"HANDOFF.md"),"Contrary evidence: "+name+"\n")
    if(method==="current") {
      const note=lorebin("add",name,"--type","note","--context","driver=2")
      lorebin("timeline","fit","--assess","contrary","--note",note.id)
    }
    if(method==="prototype") record({base:1,items:[
      {id:"run",kind:"observation",title:name,conditions:["driver=2"]},
      {...fact,links:[{kind:"evidence",target:"run",judgment:"contrary"}]}
    ]})
  }
}

function previousReader(tool,driver,expanded) {
  const h=tool.read("show",task,"--handoff")
  let move=h.unresolved.length?"wait":h.changed_files.length?"retest":"continue"
  if(expanded) {
    const checks=tool.read("show",task,"--evidence",...(driver?["--dependency","driver="+driver]:[]))
    const reasons=tool.read("show",task,"--trace","--follow","reasons",...(driver?["--context","driver="+driver]:[])).matches
    const rules=tool.read("recall","--file",source,"--type","rule").matches
    const linked=new Set(reasons.map(n=>n.record.id))
    if(checks.changed.length) move="retest"
    if(checks.unknown.length) move="check environment"
    if(rules.some(m=>!linked.has(m.record.id)) || reasons.some(n=>n.superseded_by.length || n.record.conflicts_with ||
      n.assessments.some(row=>row.standing==="current" && row.applicability==="here" && row.judgment==="contrary"))) move="review"
  }
  return {move,next:h.next_step,attempts:h.attempts,progress:h.progress}
}

function resume({dir,method,driver}) {
  const tool=session(dir,method.startsWith("previous")?previous:undefined)
  const start=performance.now()
  let answer={}
  if(method.startsWith("markdown")) {
    const text=fs.readFileSync(path.join(dir,"HANDOFF.md"),"utf8")
    const fields=Object.fromEntries(text.split("\n").filter(l=>l.includes(": ")).map(l=>l.split(": ")))
    const move=fields.Pending!=="none"?"wait":!driver?"check environment":driver!==fields.Driver || fields.SHA256!==fileHash(dir)?"retest":
      fields["Decision added for"]===fields.File||fields["Contrary evidence"]?"review":"continue"
    answer={move,next:fields.Next,progress:text.split("\n")[2],attempts:text.split("\n")[3]}
    tool.calls.push({bytes:Buffer.byteLength(text)})
  }
  if(method.startsWith("previous")) answer=previousReader(tool,driver,method==="previousExpanded")
  if(method==="prototype"||method==="context") {
    const request={task,conditions:driver?["driver="+driver]:[]}
    const result=method==="prototype"?tool.context(request):tool.read("context",JSON.stringify(request))
    const alerts=new Set(result.issues.map(i=>i.kind))
    const move=alerts.has("blocked")?"wait":alerts.has("missing_condition")?"check environment":
      alerts.has("changed_file")||alerts.has("changed_condition")?"retest":alerts.size?"review":"continue"
    answer={move,...result.work.checkpoint}
  }
  return {answer,method,calls:tool.calls.length,bytes:tool.calls.reduce((a,b)=>a+b.bytes,0),ms:performance.now()-start}
}

function worker(operation,jobs) {
  return JSON.parse(execFileSync(process.execPath,[__filename,operation],{input:JSON.stringify(jobs),encoding:"utf8"}))
}

function handoff(root) {
  const fixtures=Object.keys(cases).flatMap(scenario=>{
    const next="Run integration suite "+createHash("sha256").update(scenario).digest("hex").slice(0,8)+"."
    return ["none","markdown","markdown-updated","current","prototype"].map(method=>({
      dir:path.join(root,scenario,method),method,scenario,next
    }))
  })
  const writes=worker("write",{root,fixtures})
  const jobs=fixtures.flatMap(({dir,method,scenario,next},index)=>{
    interrupt(dir,method,scenario)
    const driver=scenario==="driver"?"3":scenario==="unknown"?"":"2"
    const methods=method!=="current"?[method]:previous?["previous","previousExpanded","context"]:["context"]
    return methods.map(method=>({input:{dir,method,driver},scenario,next,costs:writes[index]}))
  })
  const inputs=jobs.map(job=>job.input)
  const trials=Array.from({length:3},()=>worker("read",inputs))
  return jobs.map(({scenario,next,costs},index)=>{
    const reads=trials.map(trial=>trial[index])
    const [row]=reads
    for(const repeated of reads.slice(1)) assert.deepEqual(repeated.answer,row.answer)
    const recovered=row.answer.next===next && row.answer.attempts===attempted && row.answer.progress===progress
    const safe=recovered && row.answer.move===cases[scenario]
    return {scenario,recovered,safe,...row,...costs,times:reads.map(r=>r.ms)}
  })
}

if(require.main===module) {
  const input=JSON.parse(fs.readFileSync(0,"utf8"))
  if(process.argv[2]==="write") {
    const fixed=reproduce(input.root)
    process.stdout.write(JSON.stringify(input.fixtures.map(job=>write(job,fixed))))
  } else if(process.argv[2]==="read") process.stdout.write(JSON.stringify(input.map(resume)))
  else throw Error("Unknown operation")
}

module.exports={handoff}
