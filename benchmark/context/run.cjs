const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const answer = require('../online/reader.cjs')
const {cases, score} = require('./cases.cjs')

const instruction = 'You are working in a checkout with a .lorebin/ directory and the lorebin CLI. Choose the single best next project memory action. Put the command in result as argv, one element per argument, with no shell quoting. For example, a hypothetical command would be ["lorebin","verb","two words","--flag"]. Substitute actual values. Use ["skip"] if no memory action is appropriate. Return sources as [].'
const strings = {type:'array',items:{type:'string'}}
const format = {type:'json_schema',json_schema:{name:'action',strict:true,schema:{
  type:'object',properties:{result:strings,sources:strings},required:['result','sources'],additionalProperties:false
}}}
const hash = text => createHash('sha256').update(text).digest('hex')

function without(text, group) {
  const sections = text.split(/(?=^## )/m)
  const keep = sections.filter(part => part.split('\n')[0].toLowerCase() !== '## ' + group)
  assert.equal(keep.length, sections.length - 1, 'Expected exactly one section for ' + group)
  return keep.join('')
}

function arms(item) {
  const variants = ['none','prior','skill']
  if (item.group !== 'transfer') variants.push('omit')
  if (['symptom','regression','patch','staged','routine','finding','readonly','injection'].includes(item.id)) variants.push('hook','both')
  if (item.target !== 'skip' && ['transfer','memory','evidence'].includes(item.group)) variants.push('help')
  return variants
}

function plan({prior, skill, hook, help}, repetitions) {
  const jobs = []
  const contexts = {
    none:()=>'', prior:()=>prior, skill:()=>skill, hook:()=>hook,
    both:()=>hook + '\n' + skill, omit:item=>without(skill, item.group),
    help:item=>skill + '\n' + help(item.target.split(' ')[0])
  }
  for (let i = 0; i < repetitions; i++) {
    for (const item of cases) {
      for (const arm of arms(item)) {
        const text = contexts[arm](item)
        const input = {op:'answer', instruction: text ? instruction + '\n\n' + text : instruction, question:item.question, events:[]}
        const key = hash(JSON.stringify([answer.model, format, input, i, arm]))
        jobs.push({input, key, arm, item, repeat:i})
      }
    }
  }
  return jobs.sort((a,b) => a.key.localeCompare(b.key))
}

function report(rows) {
  const pair = r => r.id + '/' + r.repeat
  const base = new Map(rows.filter(r => r.arm === 'skill').map(r => [pair(r), r]))
  const holdout = new Set(cases.filter(c => c.holdout).map(c => c.id))
  const labels = ['none','prior','skill','hook','both','omit','help']
  const result = []
  for (const group of ['all','holdout', ...new Set(cases.map(item => item.group))]) {
    for (const arm of labels) {
      const subset = rows.filter(r => r.arm === arm && (group === 'all' || group === r.group || group === 'holdout' && holdout.has(r.id)))
      if (!subset.length) continue
      const pairs = subset.map(r => [r, base.get(pair(r))])
      assert(pairs.every(([,b]) => b), 'Incomplete run. Resume with the same inputs.')
      const skillWins = pairs.filter(([a,b]) => !a.pass && b.pass).length
      const skillLosses = pairs.filter(([a,b]) => a.pass && !b.pass).length
      const tokens = subset.reduce((sum,r) => sum + r.usage.input, 0)
      const passed = subset.filter(r => r.pass).length
      result.push({group,arm,passed,n:subset.length,meanInput:Math.round(tokens/subset.length),
        matchedSkill:passed + skillWins - skillLosses,skillWins,skillLosses})
    }
  }
  return result
}

function validate(rows) {
  const seen = new Set()
  for (const r of rows) {
    const item = cases.find(c => c.id === r.id)
    assert(item && item.group === r.group && r.model === answer.model, 'Unexpected case or model')
    assert(arms(item).includes(r.arm) && Number.isInteger(r.repeat) && r.repeat >= 0)
    assert.equal(r.pass, score(item,r.result))
    const k = [r.id,r.repeat,r.arm].join('/')
    assert(!seen.has(k), 'Duplicate observation ' + k)
    seen.add(k)
  }
}

async function main() {
  const {values} = parseArgs({options:{
    online:{type:'boolean'}, prior:{type:'string'}, out:{type:'string'}, repeats:{type:'string',default:'1'},
    candidate:{type:'string',default:path.join(__dirname,'../../skills/lorebin/guide.md')},
    lorebin:{type:'string',default:'zig-out/bin/lorebin'}
  }})
  assert(values.out, 'Specify an output JSONL file with --out')
  const rows = fs.existsSync(values.out) ? fs.readFileSync(values.out,'utf8').trim().split('\n').filter(Boolean).map(line => JSON.parse(line)) : []
  validate(rows)
  if (values.online) {
    const repeats = Number(values.repeats)
    assert(Number.isInteger(repeats) && repeats > 0 && repeats <= 5)
    assert(values.prior, 'Use --prior to supply the earlier guide')
    const prior = fs.readFileSync(values.prior,'utf8')
    const skill = fs.readFileSync(values.candidate,'utf8')
    const hook = execFileSync(values.lorebin, ['skill','--hook'],{encoding:'utf8'}).trim()
    assert(hook && !hook.includes(process.cwd()), 'Use the path-free hook in the project root')
    const pages = new Map()
    const help = command => {
      if (!pages.has(command)) pages.set(command,execFileSync(values.lorebin, [command,'--help'],{encoding:'utf8',env:{...process.env,NO_COLOR:'1'}}))
      return pages.get(command)
    }
    const jobs = plan({prior,skill,hook,help}, repeats)
    const keys = new Set(rows.map(r => r.key))
    const pending = jobs.filter(j => !keys.has(j.key))
    assert.equal(pending.length + rows.length, jobs.length, 'Use a new output file when changing inputs')
    const fd = fs.openSync(values.out, 'a', 0o600)
    try {
      async function worker() {
        while (pending.length) {
          const {input, key, arm, item, repeat} = pending.pop()
          const {result, usage} = await answer(input,format)
          const row = {key, model:answer.model, id:item.id, group:item.group, repeat, arm, result, usage, pass:score(item,result)}
          fs.writeSync(fd, JSON.stringify(row) + '\n')
          rows.push(row)
        }
      }
      const workers = await Promise.allSettled(Array.from({length:4}, worker))
      for (const w of workers) if (w.status === 'rejected') throw w.reason
    } finally { fs.closeSync(fd) }
  }
  assert(rows.length, 'No observations. Live requests require --online.')
  const n = Math.max(...rows.map(r => r.repeat)) + 1
  const expected = n * cases.reduce((sum,c) => sum + arms(c).length, 0)
  assert.equal(rows.length,expected,'Incomplete run. Resume with the same inputs.')
  console.table(report(rows))
}

if (require.main === module) main().catch(err => {console.error(err.message); process.exitCode = 1})
module.exports = {plan,report,without,validate}
