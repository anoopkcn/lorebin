const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {isDeepStrictEqual, parseArgs} = require('node:util')
const {tasks,notes} = require('./cases.cjs')
const {models, decode} = require('./client.cjs')
const {arms, parse, schedule, expanded} = require('./run.cjs')
const {digest,hash} = require('../../../benchmark/suite.cjs')
const {table} = require('../../../benchmark/report.cjs')

const names = {sonnet:'Sonnet 5.5', terra:'GPT-6.1 Terra', blablador:'Blablador alias-large'}
const labels = {none:'Project files', markdown:'Markdown', lorebin:'Markdown + Lorebin'}
const read = file => fs.readFileSync(file,'utf8')
const jsonLines = file => read(file).trim().split('\n').map(JSON.parse)
const percent = (n,d) => d ? (100*n/d).toFixed(1)+'%' : '-'
const seconds = ms => (ms/1000).toFixed(1)
const sum = (rows,key) => rows.reduce((total,row) => total + row[key],0)
const median = values => {
  const sorted = values.slice().sort((a,b) => a-b)
  const mid = Math.floor(sorted.length/2)
  return sorted.length % 2 ? sorted[mid] : (sorted[mid-1]+sorted[mid])/2
}

function extract(text) {
  const result = parse(text)
  if (result) return {format:'alone',result}
  const object = text?.match(/^[^{}]*(\{[^{}]*\})[^{}]*$/)
  const single = object && parse(object[1])
  return single ? {format:'prose',result:single} : {format:'invalid',result:null}
}

function publicRow({input,output,cached,written,usd,...row}) {
  return row
}

function collect(root) {
  const runs = Object.keys(models)
  if (fs.existsSync(path.join(root,'large','terra'))) runs.push('large')
  return Object.fromEntries(runs.map(key => {
    const name = key === 'large' ? 'terra' : key
    const dir = path.join(root,key === 'large' ? 'large/terra' : name)
    const manifest = JSON.parse(read(path.join(dir,'manifest.json')))
    const rows = jsonLines(path.join(dir,'rows.jsonl')).map((row,i) => {
      const trial = path.join(dir,String(i+1).padStart(2,'0'))
      const prompt = read(path.join(trial,'prompt'))
      assert.equal(hash(prompt),row.prompt)
      if (row.arm === 'lorebin') {
        row.recalled = notes.map(([,text],i)=>({id:i+1,pos:prompt.indexOf(text)}))
          .filter(n=>n.pos>=0).sort((a,b)=>a.pos-b.pos).map(n=>n.id)
      }
      if (row.status !== 'ok') return {...row,format:'invalid'}
      const events = jsonLines(path.join(trial,'events.jsonl'))
      const {answer,calls,input,output} = decode(name,events)
      assert.deepEqual([calls,input,output,parse(answer)],[row.calls,row.input,row.output,row.result])
      const {format,result} = extract(answer)
      assert(Object.keys(result || {}).every(k => /^[a-zA-Z][a-zA-Z0-9_]{0,23}$/.test(k)), 'Review output keys')
      const readAll = name === 'terra' && events.some(e=>e.type === 'item.completed' &&
        e.item.type === 'command_execution' && e.item.exit_code === 0 && /\bcat\s+.*notes\/\*\.md/.test(e.item.command))
      return {...row,format,result,...(name === 'terra' ? {readAll} : {})}
    })
    return [key,{manifest,rows:rows.map(publicRow)}]
  }))
}

function validate(data) {
  const first = data.sonnet.manifest
  const runs = Object.keys(models)
  if (data.large) runs.push('large')
  for (const key of runs) {
    const large = key === 'large'
    const name = large ? 'terra' : key
    const {manifest,rows} = data[key]
    const [,model] = models[name]
    assert.equal(manifest.model,model)
    assert.match(manifest.binary,/^[a-f0-9]{64}$/)
    assert.equal(manifest.binary,first.binary)
    assert.match(manifest.runner,/^[a-f0-9]{64}$/)
    if (large) {
      assert.equal(manifest.notes,1016)
      assert.equal(manifest.history,digest(expanded()))
    } else {
      assert.equal(manifest.runner,first.runner)
      assert.equal(manifest.notes ?? 16,16)
      if (manifest.history) assert.equal(manifest.history,digest(notes))
    }
    assert.deepEqual(rows.map(({round,task,arm}) => ({round,task,arm})),schedule(name,large))
    for (const r of rows) {
      assert(['ok','timeout'].includes(r.status))
      assert(['alone','prose','invalid'].includes(r.format))
      assert.equal(r.result === null,r.format === 'invalid')
      assert.match(r.prompt,/^[a-f0-9]{64}$/)
      if (r.arm === 'lorebin') {
        assert(Array.isArray(r.recalled) && r.recalled.length <= 3)
        assert(r.recalled.every(n=>Number.isInteger(n) && n>=1 && n<=notes.length))
      }
      const metrics = ['ms','storeMs','lookupMs','markdownMs','calls']
      assert(r.ms >= r.lookupMs)
      if (r.status === 'ok') {
        if (name === 'terra') assert.equal(typeof r.readAll,'boolean')
      } else assert.equal(r.result,null)
      for (const key of metrics) assert(Number.isSafeInteger(r[key]) && r[key] >= 0,key)
    }
  }
}

function grade(row) {
  const {expected,failed} = tasks[row.task]
  const correct = row.status === 'ok' && isDeepStrictEqual(row.result,expected)
  const repeated = !!failed && Object.entries(failed).every(([k,v]) => row.result?.[k] === v)
  return {...row, correct, repeated, tools:row.calls + Number(row.arm === 'lorebin')}
}

function summarize(rows) {
  const passed = rows.filter(r=>r.correct).length
  return {count:rows.length, passed, tools:sum(rows,'tools'), totalMs:sum(rows,'ms'),
    formatted:rows.filter(r=>r.format === 'alone').length,
    repeated:rows.filter(r=>r.repeated).length, timeouts:rows.filter(r=>r.status === 'timeout').length,
    over:rows.filter(r=>r.calls > 12).length}
}

function compare(rows, baseline) {
  const pairs = rows.filter(r=>r.arm === baseline).map(a => [a,rows.find(b=>
    b.arm === 'lorebin' && b.task === a.task && b.round === a.round)])
  const solved = pairs.filter(([a,b])=>a.correct && b.correct)
  const delta = key => solved.length ? median(solved.map(([a,b])=>b[key]-a[key])) : null
  const wins = key => solved.filter(([a,b])=>b[key]<a[key]).length
  return {n:solved.length, tools:delta('tools'), ms:delta('ms'),
    faster:wins('ms'), fewer:wins('tools'), gains:pairs.filter(([a,b])=>!a.correct && b.correct).length,
    losses:pairs.filter(([a,b])=>a.correct && !b.correct).length}
}

function report(data) {
  validate(data)
  const summary = [], byTask = [], paired = [], diagnostics = [], setup = []
  for (const [name,label] of Object.entries(names)) {
    const rows = data[name].rows.map(grade)
    for (const arm of arms) {
      const subset = rows.filter(r=>r.arm === arm)
      const s = summarize(subset)
      const prefix = [label, labels[arm]]
      const passes = group => group.filter(r=>r.correct).length+'/'+group.length
      summary.push([...prefix,s.passed+'/'+s.count,s.tools,seconds(s.totalMs)])
      byTask.push([...prefix,...Object.keys(tasks).map(task=>passes(subset.filter(r=>r.task===task))),
        passes(subset.filter(r=>!['gap','expired'].includes(r.task)))])
      diagnostics.push([...prefix,s.formatted,s.repeated,subset.filter(r=>r.task==='gap' && Number.isInteger(r.result?.mib)).length,
        s.over,s.timeouts])
      if (arm !== 'lorebin') {
        const c = compare(rows,arm)
        paired.push([...prefix,c.gains,c.losses,c.n,c.tools ?? '-',c.n ? seconds(c.ms) : '-',
          percent(c.fewer,c.n),percent(c.faster,c.n)])
      } else setup.push([label,...['markdownMs','storeMs','lookupMs'].map(k=>median(subset.map(r=>r[k])))])
    }
  }
  const section = (title,cols,values) => '## '+title+'\n\n'+table(['Model','Setup',...cols],values)
  const scale = []
  if (data.large) {
    const sizes = []
    for (const run of [data.terra,data.large]) {
      for (const arm of ['markdown','lorebin']) {
        const rows = run.rows.filter(r=>r.arm===arm).map(grade)
        const s = summarize(rows)
        sizes.push([run.manifest.notes ?? 16,labels[arm],s.passed+'/'+s.count,rows.filter(r=>r.readAll).length,
          s.tools,seconds(s.totalMs)])
      }
    }
    scale.push('## Terra with a larger history',
      'These sessions compare the same tasks with and without 1,000 additional sandbox notes. The larger runs are separate from the main comparison.',
      table(['Notes','Setup','Correct','Requested all files','Calls','Seconds'],sizes),
      'The fourth column counts sessions with a successful `cat` command that requested `notes/*.md`. The client may truncate the output before the model sees it.')
  }
  return [
    '# Fresh session results',
    'Each model answered six questions twice per setup. Markdown and Lorebin had identical notes. The harness added one automatic search to the Lorebin prompt. Calls and seconds include that lookup and failed attempts.',
    section('All sessions',['Correct','Calls','Seconds'],summary),
    'Compare each model with itself because the clients expose different tools.',
    section('Answers by task',['Retry','Pool','Batch','Latency','Expired','Gap','First four'],byTask),
    'Project files contain enough information to answer the first four questions. Expired needs a past measurement. Gap calls for a null result.',
    section('Lorebin compared with each baseline',['Gains','Losses','Both correct','Call change','Seconds change','Fewer calls','Faster'],paired),
    'Gains and losses count changes in correctness. The other columns use only pairs where both answers passed on the same model, task and round. Changes are median paired differences from the named baseline. Negative numbers mean Lorebin used less. The last columns count strict wins as a share of all such pairs.',
    section('Diagnostics',['Object alone','Known bad choice','Guessed size','Over 12 calls','Timeouts'],diagnostics),
    'Object alone allows Markdown fences. Known bad choices are a two-attempt cap, the unadjusted pool default, the old driver batch or the old backend size. Guessed size counts any numeric approval on the gap question. A response can count in both columns.',
    '## Median setup and lookup times\n\n'+table(['Client model','Write 16 files (ms)','Initialize and save 16 records (ms)','Recall (ms)'],setup),
    'The harness timed local writes of prepared notes separately. These times exclude the work of investigating and drafting them.',
    ...scale
  ].join('\n\n')+'\n'
}

function serialize(data) {
  const runs = Object.entries(data).map(([name,{manifest,rows}]) => {
    const records = rows.map(r=>'      '+JSON.stringify(publicRow(r))).join(',\n')
    return '  '+JSON.stringify(name)+': {\n    "manifest": '+JSON.stringify(manifest)+',\n    "rows": [\n'+records+'\n    ]\n  }'
  })
  return '{\n'+runs.join(',\n')+'\n}\n'
}

module.exports = {collect, extract, grade, summarize, compare, report, validate, labels, names, serialize, publicRow}

if (require.main === module) {
  const {values} = parseArgs({options:{collect:{type:'string'},out:{type:'string'},data:{type:'string'}}})
  const data = values.collect ? collect(values.collect) : JSON.parse(read(values.data || path.join(__dirname,'results.json')))
  const text = report(data)
  if (values.out) {
    fs.mkdirSync(values.out)
    fs.writeFileSync(path.join(values.out,'results.json'),serialize(data))
    fs.writeFileSync(path.join(values.out,'RESULTS.md'),text)
    fs.writeFileSync(path.join(values.out,'sessions.svg'),require('./chart.cjs')(data))
    fs.writeFileSync(path.join(values.out,'sessions-mobile.svg'),require('./chart.cjs')(data,true))
  }
  process.stdout.write(text)
}
