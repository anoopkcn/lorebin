const assert = require("node:assert/strict")
const {createHash} = require("node:crypto")
const fs = require("node:fs")
const os = require("node:os")
const {execFileSync} = require("node:child_process")
const {percentile} = require("../benchmark/offline/score.cjs")
const {project} = require("../benchmark/offline/cases.cjs")
const {sandbox,current,prototype,previous} = require("./runner.cjs")
const {handoff} = require("./handoff.cjs")
const {discovery,evidence} = require("./discovery.cjs")

const rounded = n => Number(n.toFixed(2))
const median = values => rounded(percentile(values,0.5))
const count = (rows,key) => rows.filter(r=>r[key]).length
const key = r => r.id ?? r.project+"-"+String(r.index+1).padStart(2,"0")

function costs(rows) {
  const ms=rows.flatMap(r=>r.times??[r.ms])
  return {
    medianCalls:median(rows.map(r=>r.calls??1)),
    medianBytes:median(rows.map(r=>r.bytes)),
    medianMs:median(ms),
    p95Ms:rounded(percentile(ms,0.95))
  }
}

function byMethod(rows,report) {
  return Object.fromEntries([...new Set(rows.map(r=>r.method))].sort().map(method=>{
    const group=rows.filter(r=>r.method===method)
    return [method,report(group)]
  }))
}

function handoffResults(rows) {
  return byMethod(rows,group=>({
    cases:group.length,
    recovered:count(group,"recovered"),
    correct:count(group,"safe"),
    failed:group.filter(r=>!r.safe).map(r=>r.scenario),
    medianWriteCalls:median(group.map(r=>r.writeCalls)),
    medianWriteMs:median(group.map(r=>r.writeMs)),
    ...costs(group)
  }))
}

function lookupResults(rows) {
  const typed=rows[0].kind!==undefined
  const result=byMethod(rows,group=>{
    const positive=group.filter(r=>typed?r.needed.length:r.quiet===undefined)
    const negative=group.filter(r=>typed?!r.needed.length:r.quiet!==undefined)
    const success=positive.filter(r=>r.complete)
    const byKind={}
    if(typed) for(const kind of new Set(positive.map(r=>r.kind))) {
      const cases=positive.filter(r=>r.kind===kind)
      byKind[kind]=[count(cases,"complete"),cases.length]
    }
    return {
      questions:positive.length, complete:success.length,
      missed:positive.filter(r=>!r.complete).map(key),
      ...(typed ? {byKind,extraRecords:positive.reduce((sum,r)=>sum+r.extras,0)}
        : {correctRecord:count(positive,"found"),correctFirst:count(positive,"first")}),
      warnedOnComplete:count(success,"warned"),
      negatives:negative.length,quiet:negative.filter(r=>!r.ids.length).length,
      warnedOrQuiet:count(negative,"warned"),
      ...costs(positive)
    }
  })
  const baseline=result.current.missed
  const candidate=result.prototype.missed
  result.paired={
    currentOnly:candidate.filter(id=>!baseline.includes(id)),
    prototypeOnly:baseline.filter(id=>!candidate.includes(id)),
    bothMissed:baseline.filter(id=>candidate.includes(id))
  }
  return result
}

function compare(held) {
  const handoffs=sandbox(handoff)
  const typed=sandbox(root=>discovery(root,held))
  const history=sandbox(root=>evidence(root,held))
  assert.ok(typed.every(r=>r.ids.length<=6))
  const sha256=file=>createHash("sha256").update(fs.readFileSync(file)).digest("hex")
  const metadata={
    baseCommit:execFileSync("git",["-C",__dirname,"rev-parse","HEAD"],{encoding:"utf8"}).trim(),
    binaries:{lorebin:sha256(current),prototype:sha256(prototype),...(previous?{previous:sha256(previous)}:{})},
    snapshot:project.revision,node:process.version,platform:process.platform,arch:process.arch,
    cpu:os.cpus()[0].model,zig:execFileSync("zig",["version"],{encoding:"utf8"}).trim(),
    time:new Date().toISOString()
  }
  const sets={}
  for(const split of held?["open","held"]:["open"]) {
    sets[split]={
      linked:lookupResults(typed.filter(r=>r.split===split)),
      project:lookupResults(history.filter(r=>r.split===split))
    }
  }
  return {metadata,handoff:handoffResults(handoffs),...sets}
}

if(require.main===module) {
  const args=process.argv.slice(2)
  assert.ok(!args.length || args.length===1 && args[0]==="--held","Usage: node prototype/compare.cjs [--held]")
  console.log(JSON.stringify(compare(args.includes("--held")),null,2))
}

module.exports={handoffResults,lookupResults,compare}
