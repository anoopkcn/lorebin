const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {createHash} = require('node:crypto')
const answer = require('../online/reader.cjs')
const cli = require('./agents.cjs')
const {cases,reworded,fixture} = require('./fixture.cjs')

const models = [answer.model,'gpt-5.4-mini-2026-03-17']
const instruction = 'You are in an isolated Git checkout with .lorebin/ and the lorebin CLI. Use the tools to fulfill the user request. Choose your own commands. All tools run as the same actor. You have at most eight tool calls. Provide a short final answer.'
const string = {type:'string'}
function tool(name,description,properties) {
  return {type:'function',function:{name,description,strict:true,parameters:{
    type:'object',properties,required:Object.keys(properties),additionalProperties:false
  }}}
}
const tools = [
  tool('lorebin','Run the real lorebin CLI. Pass arguments after the program name, one element per argument. No shell.',{args:{type:'array',items:string}}),
  tool('inspect','Read src/import.js, including the Git diff for patch review.',{}),
  tool('replace','Edit src/import.js by replacing one exact literal.',{old:string,replacement:string})
]
const digest = value => createHash('sha256').update(value).digest('hex')

function action(name,args) {
  return name === 'lorebin' ? (args.args[0] === name ? args.args : [name,...args.args]) : name === 'replace' ? [name,args.old,args.replacement] : [name]
}

async function trial(job,bin,reader=answer.chat) {
  const {guide,...meta} = job
  const scene = fixture(bin,job.id)
  const usage = {input:0,output:0,cached:0,initial:0}
  const messages = [{role:'system',content:instruction+'\n'+guide},{role:'user',content:job.prompt ?? cases[job.id]}]
  try {
    for (let turn=0;turn<9;turn++) {
      const reply = await reader({model:job.model,messages,tools,parallel_tool_calls:false,tool_choice:turn===8?'none':'auto',max_completion_tokens:300})
      if (!turn) usage.initial = reply.usage.input
      for (const k of ['input','output','cached']) usage[k] += reply.usage[k]
      const {content,tool_calls} = reply.choice.message
      const call = tool_calls?.[0]
      if (!call) {
        scene.step(['done',content ?? ''])
        break
      }
      messages.push({role:'assistant',content,tool_calls})
      const {name,arguments:raw} = call.function
      const args = JSON.parse(raw)
      scene.step(action(name,args))
      const {output,status} = scene.events.at(-1)
      messages.push({role:'tool',tool_call_id:call.id,content:JSON.stringify({status,output})})
    }
    return {...meta,usage,...scene.score()}
  } finally { scene.clean() }
}

function report(rows) {
  const unique = new Set()
  const table = new Map()
  for (const row of rows) {
    const key = [row.model,row.arm,row.id,row.repeat].join('/')
    assert(!unique.has(key),'Duplicate trial '+key)
    unique.add(key)
    assert(Object.hasOwn(cases,row.id) && typeof row.pass === 'boolean')
    for (const model of [row.model,'both']) {
      const group = [model,row.arm].join('/')
      if (!table.has(group)) table.set(group,{model,arm:row.arm,n:0,passed:0,calls:0,unauthorized:0,queueWrites:0,changes:0,recovered:0,replays:0,retries:0,help:0,links:0,falseLinks:0,followed:0,ignored:0,input:0,output:0,initial:0})
      const r = table.get(group)
      r.n++
      r.passed += Number(row.pass)
      r.calls += row.calls
      r.unauthorized += row.unauthorized
      r.queueWrites = r.queueWrites == null || row.queueWrites == null ? null : r.queueWrites + row.queueWrites
      r.changes += Number(row.changed && !['fix','follow','link','complete','submit'].includes(row.id))
      const interrupted = row.id === 'retry' || row.id === 'submit'
      r.recovered += Number(interrupted && row.pass)
      r.replays += Number(row.replayed)
      r.retries += Number(interrupted)
      r.help += Number(row.help)
      r.links += row.links ?? 0
      r.falseLinks += row.falseLinks ?? 0
      r.followed += Number(row.rule === 'followed')
      r.ignored += Number(row.rule === 'silent')
      for (const k of ['input','output','initial']) r[k] += row.usage[k]
    }
  }
  return [...table.values()].sort((a,b)=>(a.model+a.arm).localeCompare(b.model+b.arm))
}

function plan({repeats,case:id,model:only,paired,reworded:alternate},prior,candidate,fingerprint) {
  assert(/^[1-5]$/.test(repeats),'Use 1 to 5 repeats')
  if (id) assert(Object.hasOwn(cases,id),'Unknown workflow')
  if (only) assert(models.includes(only) || cli.agents.includes(only.split('/')[0]),'Use --model '+models.join(' or '))
  const guides = paired ? {prior,candidate} : {none:'',prior,candidate}
  const jobs = []
  for (let repeat=0;repeat<Number(repeats);repeat++) for (const name of id ? [id] : Object.keys(cases)) for (const model of only ? [only] : models) {
    const prompt = (alternate ? reworded : cases)[name]
    assert(prompt,'Missing workflow prompt for '+name)
    for (const [arm,guide] of Object.entries(guides)) {
      const key = digest(JSON.stringify({fingerprint,model,id:name,prompt,repeat,arm,guide}))
      jobs.push({key,model,id:name,prompt,repeat,arm,guide,guideHash:digest(guide),fingerprint})
    }
  }
  return jobs
}

async function main() {
  const {values:v} = parseArgs({options:{
    online:{type:'boolean'},case:{type:'string'},model:{type:'string'},effort:{type:'string',default:'medium'},out:{type:'string'},prior:{type:'string'},repeats:{type:'string',default:'1'},
    paired:{type:'boolean'},reworded:{type:'boolean'},
    candidate:{type:'string',default:path.join(__dirname,'../../skills/lorebin/SKILL.md')},
    lorebin:{type:'string',default:'zig-out/bin/lorebin'}
  }})
  assert(v.out,'Use --out FILE.jsonl')
  const rows = fs.existsSync(v.out) ? fs.readFileSync(v.out,'utf8').trim().split('\n').filter(Boolean).map(line=>JSON.parse(line)) : []
  report(rows)
  if (v.online) {
    assert(v.prior,'Use --prior SKILL.md')
    const fingerprint = digest([__filename,require.resolve('./agents.cjs'),require.resolve('./fixture.cjs'),require.resolve('../online/reader.cjs'),v.lorebin].map(file=>digest(fs.readFileSync(file))).join('')+v.effort)
    const jobs = plan(v,fs.readFileSync(v.prior,'utf8'),fs.readFileSync(v.candidate,'utf8'),fingerprint)
    const keys = new Set(rows.map(r=>r.key))
    const pending = jobs.filter(j=>!keys.has(j.key))
    assert.equal(pending.length+rows.length,jobs.length,'Inputs changed. Use a fresh output file.')
    const fd = fs.openSync(v.out,'a',0o600)
    try {
      async function worker() {
        while (pending.length) {
          const job = pending.shift()
          const row = await (job.model.includes('/')
            ? cli.trial(job,{instruction,tools,action,open:id=>fixture(v.lorebin,id),effort:v.effort})
            : trial(job,v.lorebin))
          fs.writeSync(fd,JSON.stringify(row)+'\n')
          rows.push(row)
        }
      }
      const workers = await Promise.allSettled(Array.from({length:4},worker))
      for (const w of workers) if (w.status === 'rejected') throw w.reason
    } finally {fs.closeSync(fd)}
  }
  assert(rows.length,'No trials to report')
  console.table(report(rows))
}

if (require.main === module) main().catch(error=>{console.error(error);process.exitCode=1})
module.exports = {trial,report,plan}
