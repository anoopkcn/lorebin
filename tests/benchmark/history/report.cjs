const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const {parseArgs} = require('node:util')
const {table} = require('../../../benchmark/report.cjs')
const {hash,digest} = require('../../../benchmark/suite.cjs')
const {models,decode} = require('../sessions/client.cjs')
const {names,extract,publicRow} = require('../sessions/report.cjs')
const {snapshots,cases,git} = require('./fixture.cjs')
const {schedule,protocol} = require('./run.cjs')
const {grade,scope} = require('./checks.cjs')

const read = file=>fs.readFileSync(file,'utf8')
const json = file=>JSON.parse(read(file))
const tasks = {planner:'Tag filter',audit:'Reader audit',noise:'Report change',weak:'Recall fix'}
const arms = {git:'Git',lorebin:'Git + Lorebin'}
const initialProtocol = '9f6c1a25d7ac73464fd0966e8c881f25e0f406157f7ccb3157062690a61b8dcc'

const answerHash = answer=>digest(Object.keys(answer).sort().map(key=>[key,answer[key]]))

function exportRow(raw) {
  const row = publicRow(raw)
  if (row.task==='audit' && row.result) {
    row.answerHash = answerHash(row.result)
    delete row.result
  }
  return row
}

function passed(row) {
  if (row.task==='audit' && row.answerHash) {
    return row.status==='ok' && scope(row) && row.answerHash===answerHash(cases.audit.expected)
  }
  return grade(row)
}

function serialize({inputs,runs}) {
  const entries = Object.entries(runs).map(([name,{manifest,rows}])=>[name,{manifest,rows:rows.map(exportRow)}])
  return JSON.stringify({inputs,runs:Object.fromEntries(entries)},null,2)+'\n'
}

function audit(name,r,events) {
  const {answer,calls,error,limit,...usage} = decode(name,events)
  assert.equal(r.calls,calls)
  if (r.status!=='timeout') {
    assert(!error || limit)
    for (const [k,v] of Object.entries(usage)) assert.equal(r[k],v)
    if (cases[r.task].expected && r.status==='ok') assert.deepEqual(r.result,extract(answer).result)
  }
  if (name==='terra') {
    r.shell = calls
    r.calls = events.filter(e=>e.type==='item.completed' && e.item.type==='tool_call').length
  }
  if (name==='sonnet') {
    r.denied = events.filter(e=>e.type==='user').flatMap(e=>e.message.content)
      .filter(c=>c.is_error && String(c.content).startsWith('Permission to use')).length
  }
  const inputs = events.flatMap(e=>{
    if (e.type==='item.completed' && e.item.type==='command_execution') return [e.item.command]
    if (e.type==='assistant') return e.message.content.filter(c=>c.type==='tool_use').map(c=>c.input)
    if (e.type==='tool_execution_start') return [e.args]
    return []
  })
  r.recordPath = r.arm==='lorebin' && inputs.some(input=>{
    const text = typeof input==='string' ? input : input.command || input.path || input.file_path || ''
    return /(?:^|[\s'"/])\.lorebin(?:[\s'"/]|$)/.test(text)
  })
}

function checkRecords(cwd,arm,meta) {
  const dir = path.join(cwd,'.lorebin','records')
  if (arm==='git') return assert(!fs.existsSync(dir))
  const files = fs.readdirSync(dir).sort().map(id=>read(path.join(dir,id,'RECORD.md')))
  assert.equal(files.length,meta.records)
  assert.equal(hash(files.join('\n')),meta.corpus)
  assert.equal(hash(fs.readFileSync(path.join(cwd,'lb'))),meta.binary)
}

function collect(root) {
  const inputs = Object.fromEntries([...new Set(Object.values(snapshots))].map(sha=>
    [sha,json(path.join(root,'base',sha,'meta.json'))]))
  const runs = {}
  for (const name of Object.keys(models)) {
    const dir = path.join(root,name)
    const manifest = json(path.join(dir,'manifest.json'))
    assert([initialProtocol,protocol()].includes(manifest.protocol))
    const rows = schedule(name).map((job,i)=>{
      const d = path.join(dir,String(i+1))
      const r = json(path.join(d,'result.json'))
      if (r.protocol) assert.equal(r.protocol,protocol())
      else assert.equal(manifest.protocol,initialProtocol)
      assert.equal(r.prompt,hash(read(path.join(d,'prompt'))))
      const cwd = path.join(d,'project')
      const meta = inputs[snapshots[job.task]]
      assert.equal(git(cwd,'rev-parse','HEAD'),meta.head)
      assert.deepEqual(git(cwd,'status','--porcelain','--untracked-files=all').split('\n').filter(Boolean),r.changed)
      assert.equal(hash(git(cwd,'diff','HEAD','--')),r.diff)
      checkRecords(cwd,job.arm,meta)
      const lines = read(path.join(d,'events.jsonl')).split('\n')
      if (r.status==='timeout') lines.pop()
      const events = lines.filter(Boolean).map(JSON.parse)
      audit(name,r,events)
      if (!cases[r.task].expected && scope(r)) {
        r.checks = json(path.join(d,'checks.json'))
        assert.equal(r.checks.files,digest(r.changed.map(line=>{
          const file=line.slice(3)
          return [file,hash(fs.readFileSync(path.join(cwd,file)))]
        })))
      }
      return exportRow(r)
    })
    runs[name] = {manifest,rows}
  }
  return {inputs,runs}
}

function validate({inputs,runs}) {
  for (const sha of Object.values(snapshots)) {
    const meta=inputs[sha]
    assert.equal(meta.rev,sha)
    assert(meta.commits>0 && meta.records>0)
    assert.match(meta.head,/^[0-9a-f]{40}$/)
    assert.match(meta.corpus,/^[0-9a-f]{64}$/)
  }
  for (const [name,[,model]] of Object.entries(models)) {
    const {manifest,rows} = runs[name]
    assert.equal(manifest.model,model)
    assert.equal(manifest.protocol,runs.sonnet.manifest.protocol)
    assert.match(manifest.protocol,/^[a-f0-9]{64}$/)
    assert.deepEqual(rows.map(({task,arm,seconds})=>({task,arm,seconds})),schedule(name))
    for (const row of rows) {
      assert(['ok','timeout','turn_limit'].includes(row.status))
      for (const metric of ['calls','history','query','ms']) assert(Number.isSafeInteger(row[metric]) && row[metric]>=0)
      assert.equal(typeof row.recordPath,'boolean')
      if (row.arm==='git') assert(!row.query && !row.recordPath)
      if (row.answerHash!==undefined) {
        assert.equal(row.task,'audit')
        assert.equal(row.result,undefined)
        assert.match(row.answerHash,/^[a-f0-9]{64}$/)
      }
      if (!cases[row.task].expected && scope(row)) {
        assert.equal(row.checks.suite,row.checks.visible && row.checks.original)
        if (row.checks.suite) assert(row.checks.built)
        for (const k of ['suite','private','regression']) assert.equal(typeof row.checks[k],'boolean')
      }
      assert.equal(row.prompt,runs.sonnet.rows.find(r=>r.task===row.task && r.arm===row.arm).prompt)
    }
  }
}

const seconds = ms=>(ms/1000).toFixed(1)
const total = (rows,fn)=>rows.reduce((n,r)=>n+fn(r),0)
function stats(rows) {
  return {count:rows.length,passed:rows.filter(passed).length,
    ms:total(rows,r=>r.ms),calls:total(rows,r=>r.calls),used:rows.filter(r=>r.query || r.recordPath).length}
}

function compare(rows) {
  const matched = Object.keys(tasks).filter(t=>Object.keys(arms).every(arm=>
    rows.some(r=>r.task===t && r.arm===arm && passed(r))))
  return Object.entries(arms).map(([arm,setup])=>{
    const subset = rows.filter(r=>r.arm===arm)
    return {setup,subset,all:stats(subset),paired:stats(subset.filter(r=>matched.includes(r.task)))}
  })
}

function report(data) {
  validate(data)
  const overview=[], details=[], pairs=[]
  for (const [name,label] of Object.entries(names)) {
    const {rows}=data.runs[name]
    for (const {setup,subset,all:s,paired:m} of compare(rows)) {
      overview.push([label,setup,s.passed+'/'+s.count,s.calls,seconds(s.ms)])
      pairs.push([label,setup,m.count,m.count ? m.calls : '-',m.count ? seconds(m.ms) : '-'])
      for (const r of subset) {
        const late = r.checks && grade({...r,status:'ok'}) ? ' (patch passed checks)' : ''
        const verdict = passed(r) ? 'Pass' : r.status!=='ok' ? r.status.replace('_',' ')+late :
          cases[r.task].expected ? 'Answer failed' : !scope(r) ? 'Edits incomplete' :
          !r.checks.built ? 'Build failed' : !r.checks.suite ? 'Suite failed' :
          !r.checks.private ? 'Probe failed' : 'Regression failed'
        const memory = [r.query && './lb',r.recordPath && 'Path'].filter(Boolean).join(' + ') || '-'
        details.push([label,setup,tasks[r.task],verdict,r.calls,seconds(r.ms),r.history,memory])
      }
    }
  }
  const section = (title,cols,values)=>'## '+title+'\n\n'+table(['Model','Setup',...cols],values)
  const rows = Object.values(data.runs).flatMap(run=>run.rows)
  const [base,withMemory] = Object.keys(arms).map(arm=>stats(rows.filter(r=>r.arm===arm)))
  const byTask = Object.entries(tasks).map(([task,label])=>{
    const [git,records] = Object.keys(arms).map(arm=>stats(rows.filter(r=>r.task===task && r.arm===arm)))
    return [label,git.passed+'/'+git.count,records.passed+'/'+records.count,records.used+'/'+records.count]
  })
  const consistent = Object.values(data.runs).flatMap(({manifest,rows})=>
    rows.filter(r=>rows.filter(other=>other.task===r.task).every(other=>
      (other.protocol ?? manifest.protocol)===(r.protocol ?? manifest.protocol))))
  const sensitivity = Object.keys(arms).map(arm=>stats(consistent.filter(r=>r.arm===arm)))
  return [
    '# Git and Lorebin on historical checkouts',
    'Agents passed '+base.passed+' of '+base.count+' tasks with Git alone and '+withMemory.passed+' of '+withMemory.count+' with Git and Lorebin. In '+withMemory.used+' of the '+withMemory.count+' sessions with records, a tool explicitly named the memory command or the record directory.',
    'Each model attempted two investigations and two code changes once per setup. Both setups included the same source, Git history and historical build. Only the second had the original project records and instructions for searching them.',
    table(['Task','Git passes','Git + Lorebin passes','Sessions that looked for records'],byTask),
    'The last column counts sessions with Lorebin where a tool named the memory command or record directory. The agents chose what to search. With one attempt per setup, differences can occur even when the agent never reads a record.',
    ...(consistent.length===rows.length ? [] : ['The runner changed during collection. Excluding pairs with different runner versions gives '+
      sensitivity[0].passed+'/'+sensitivity[0].count+' passes for Git and '+sensitivity[1].passed+'/'+sensitivity[1].count+
      ' for Git with Lorebin. See the [collection notes](README.md#collection-notes) for the change.']),
    section('All attempts',['Passed','Calls','Seconds'],overview),
    'Time and calls include failed attempts and timeouts.',
    section('Tasks solved in both setups',['Tasks','Calls','Seconds'],pairs),
    'These totals use the same successful tasks within each model. Compare each model with itself because the clients have different tools and prompts.',
    section('Individual sessions',['Task','Outcome','Calls','Seconds','Git history','Memory'],details),
    'Git history counts shell commands that mention `git log`, `git show` or `git blame`. Memory shows whether a command mentioned `./lb` or a tool named a `.lorebin` path in the setup with records. A mention shows an attempt. It cannot establish that the agent used the result.',
    'See the [protocol](README.md) for the frozen inputs and checks. The [session rows](results.json) include timings, tool counts and test outcomes.'
  ].join('\n\n')+'\n'
}

module.exports = {collect,validate,report,stats,compare,tasks,arms,serialize}

if (require.main===module) {
  const {values} = parseArgs({options:{collect:{type:'string'},out:{type:'string'}}})
  const data = values.collect ? collect(values.collect) : json(path.join(__dirname,'results.json'))
  const result = report(data)
  if (values.out) {
    const chart = require('./chart.cjs')
    fs.mkdirSync(values.out)
    fs.writeFileSync(path.join(values.out,'results.json'),serialize(data))
    fs.writeFileSync(path.join(values.out,'RESULTS.md'),result)
    fs.writeFileSync(path.join(values.out,'history.svg'),chart(data))
    fs.writeFileSync(path.join(values.out,'history-mobile.svg'),chart(data,true))
  }
  process.stdout.write(result)
}
