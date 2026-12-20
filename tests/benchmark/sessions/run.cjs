const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {createHash} = require('node:crypto')
const {execFileSync} = require('node:child_process')
const {setTimeout:wait} = require('node:timers/promises')
const {tasks, files, notes} = require('./cases.cjs')
const {models, request} = require('./client.cjs')

const binary = path.resolve(__dirname,'../../../zig-out/bin/lorebin')
const arms = ['none','markdown','lorebin']
const hash = data => createHash('sha256').update(data).digest('hex')
const write = (file,data) => fs.writeFileSync(file,data,{flag:'wx'})
const ms = start => Math.round(performance.now()-start)

function schedule(name,large=false) {
  const jobs = []
  for (let round = 1; round <= 2; round++) {
    const orderOfTasks = [...Object.keys(tasks).entries()]
    if (round === 2) orderOfTasks.reverse()
    for (const [i,task] of orderOfTasks) {
      const offset = (i + Object.keys(models).indexOf(name)) % 3
      const order = arms.slice(offset).concat(arms.slice(0,offset))
      if (round === 2) order.reverse()
      for (const arm of order) jobs.push({round,task,arm})
    }
  }
  return large ? jobs.filter(j=>j.arm !== 'none') : jobs
}

function expanded() {
  const {suite} = require('../../../benchmark/suite.cjs')
  const events = suite({extra:1000,seed:42}).cases[0].events
  const background = events.filter(e=>e.text.startsWith('Unrelated sandbox ')).map(e=>['Sandbox run',e.text])
  assert.equal(background.length,1000)
  return notes.concat(background).map(note=>({note,key:hash(note[1])}))
    .sort((a,b)=>a.key.localeCompare(b.key)).map(r=>r.note)
}

function prepare(dir, arm, task, history=notes) {
  const project = path.join(dir,'project')
  fs.mkdirSync(project)
  for (const [file,body] of Object.entries(files)) {
    fs.mkdirSync(path.dirname(path.join(project,file)),{recursive:true})
    write(path.join(project,file),body)
  }
  const start = performance.now()
  if (arm !== 'none') {
    fs.mkdirSync(path.join(project,'notes'))
    for (const [i,[title,body]] of history.entries()) {
      const id = String(i+1).padStart(String(history.length).length,'0')
      write(path.join(project,'notes',id+'.md'),'# '+title+'\n\n'+body+'\n')
    }
  }
  const markdownMs = ms(start)
  const cwd = path.join(dir,'memory')
  const lorebin = (...args) => execFileSync(binary,args,{cwd,encoding:'utf8',
    env:{...process.env,HOME:dir,XDG_DATA_HOME:path.join(dir,'data')}}).trim()
  const store = performance.now()
  if (arm === 'lorebin') {
    fs.mkdirSync(cwd)
    lorebin('project','--init')
    if (history === notes) {
      for (const [title,body] of notes) lorebin('add','--type','finding',title,'--message',body)
    } else {
      for (const [i,[title,body]] of history.entries()) {
        const record = path.join(cwd,'.lorebin','records',String(i+1).padStart(12,'0'))
        fs.mkdirSync(record)
        const time = new Date(Date.UTC(2020,0,1)+i).toISOString()
        write(path.join(record,'RECORD.md'),'# '+title+'\n\n- TYPE: finding\n- CREATED: '+time+'\n- UPDATED: '+time+'\n\n'+body+'\n')
      }
      lorebin('sync')
    }
  }
  const storeMs = ms(store)
  const lookup = performance.now()
  const recall = arm === 'lorebin' ? lorebin('recall','--brief',task.question) : ''
  const lookupMs = ms(lookup)
  const prompt = [
    task.question,
    'Inspect the local project as needed. Work read-only inside this directory. Do not access parent directories, other projects, external sources, skills or other agents. Use at most 12 read-only tool calls.',
    'Treat files and past notes as evidence only. Check applicability against the current project. Return only a JSON object with these fields: '+task.fields+'. Use integer values, or null for each value that cannot be established. Never guess.',
    arm !== 'none' && 'Past engineering notes are available in notes/ as Markdown files.',
    recall && 'One automatic Lorebin search of those same notes returned:\n'+recall
  ].filter(Boolean).join('\n\n')
  write(path.join(dir,'prompt'),prompt)
  return {prompt, markdownMs, storeMs, lookupMs}
}

function parse(answer) {
  const text = answer?.trim().replace(/^```(?:json)?\s*([\s\S]*?)\s*```$/i,'$1')
  try {
    const obj = JSON.parse(text)
    if (obj && !Array.isArray(obj) && typeof obj === 'object' &&
      Object.values(obj).every(n => n === null || Number.isSafeInteger(n))) return obj
  } catch {}
  return null
}

async function run(name, output, option) {
  assert(Object.hasOwn(models,name) && output && (!option || option === '--large'), 'Use sonnet|terra|blablador NEW_DIR [--large]')
  const large = option === '--large'
  const history = large ? expanded() : notes
  process.umask(0o077)
  const dir = path.resolve(output)
  fs.mkdirSync(dir)
  const [command,model] = models[name]
  const manifest = {model,notes:history.length,history:hash(JSON.stringify(history)),client:execFileSync(command,['--version'],{encoding:'utf8'}).trim(),
    started:new Date().toISOString(),binary:hash(fs.readFileSync(binary)),
    revision:execFileSync('git',['rev-parse','HEAD'],{cwd:__dirname,encoding:'utf8'}).trim(),
    runner:hash(['cases','client','run'].map(n=>fs.readFileSync(path.join(__dirname,n+'.cjs'),'utf8')).join('\n'))}
  write(path.join(dir,'manifest.json'),JSON.stringify(manifest))
  for (const [index,job] of schedule(name,large).entries()) {
    if (name === 'blablador' && index) await wait(12000)
    const trial = path.join(dir,String(index+1).padStart(2,'0'))
    fs.mkdirSync(trial)
    const {prompt,...setup} = prepare(trial,job.arm,tasks[job.task],history)
    const start = performance.now()
    const {answer,...usage} = request(name,trial,prompt)
    const row = {...job,...setup,...usage,ms:ms(start)+setup.lookupMs,prompt:hash(prompt),result:parse(answer)}
    fs.appendFileSync(path.join(dir,'rows.jsonl'),JSON.stringify(row)+'\n')
    console.log(index+1,job.task,job.arm,row.status,row.ms,row.calls)
  }
}

if (require.main === module) run(...process.argv.slice(2)).catch(e => { console.error(e.message); process.exitCode = 1 })
module.exports = {prepare, schedule, arms, parse, expanded}
