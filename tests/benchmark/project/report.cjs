const assert = require('node:assert/strict')
const path = require('node:path')
const fs = require('node:fs')
const {parseArgs} = require('node:util')
const {table} = require('../../../benchmark/report.cjs')
const {tasks,category} = require('./cases.cjs')
const {names,labels,categories,passed,stats,difference,spread,validate,collect,groups} = require('./score.cjs')
const {arms} = require('./run.cjs')
const {read,write} = require('./fixture.cjs')

const titles = {
  planner:'SQLite query plan',boundary:'Shallow blame',append:'Appended output',proximity:'Word proximity',ignored:'Ignored files',
  updated:'Timestamp headers',stamps:'Cache stamps',inputs:'Verification inputs',spelling:'Spelling correction',identifiers:'Identifier limit',
  checkout:'Checkout selection',fork:'Independent forks',recovery:'Interrupted acceptance',merge:'Accept into a record',scope:'Cross-project ranking',
  staged:'Staged changes',baseline:'Recorded Git state',overlap:'Weak matches',patch:'Patch limits',resolution:'Decision sources',
  unrelated:'Unrelated searches',corrections:'One typo',support:'Multiple records',names:'Shared names',reader:'Reader audit',bridge:'Indirect evidence',
  kubernetes:'Deployment policy',retries:'Example retry count',latency:'Missing latency',scale:'Missing scale test'
}
const seconds = ms=>ms===null ? '-' : (ms/1000).toFixed(1)
const ratio = s=>s.passed+'/'+s.count
const count = n=>n.toLocaleString('en-US')

function report(data) {
  validate(data)
  const {overall,sections,models} = groups(data)
  const denials = arms.map(k=>data.runs.sonnet.rows.filter(r=>r.arm===k).reduce((n,r)=>n+r.denied,0))
  const all = [], pairs = [], changes = [], breakdown = [], use = [], measurements = []
  for (const [group,values] of Object.entries(sections)) {
    breakdown.push([categories[group],...arms.map(k=>ratio(values[k]))])
  }
  for (const [name,label] of Object.entries(names)) {
    const {rows} = data.runs[name]
    const {all:summary,paired} = models[name]
    for (const k of arms) {
      const r = summary[k], p = paired[k]
      all.push([label,labels[k],ratio(r),r.timeout,r.turns,r.calls,seconds(r.ms),count(r.input),count(r.output)])
      pairs.push([label,labels[k],p.count,p.medianCalls ?? '-',seconds(p.medianMs)])
      const m = stats(rows.filter(row=>row.arm===k && category(tasks[row.task])==='measurement'))
      measurements.push([label,labels[k],ratio(m),m.calls,seconds(m.ms),count(m.input)])
      if (k!=='git') {
        const reviews = rows.filter(row=>row.arm===k && tasks[row.task].edit)
        use.push([label,labels[k],r.lookups+'/'+r.count,stats(reviews).reviewed+'/'+reviews.length])
      }
    }
    for (const [from,to] of [['git','lorebin'],['git','records'],['lorebin','records']]) {
      const {both,gained,lost,neither} = difference(rows,from,to)
      changes.push([label,labels[from],labels[to],both,gained,lost,neither])
    }
  }
  const taskRows = []
  for (const [task,definition] of Object.entries(tasks)) {
    const cells = arms.map(k=>Object.keys(names).map(name=>{
      const run = data.runs[name]
      const r = run.rows.find(row=>row.task===task && row.arm===k)
      if (passed(r)) return 'P'
      return r.status==='timeout' ? 'T' : r.status==='turn_limit' ? 'L' : 'F'
    }).join(' '))
    taskRows.push([titles[task],categories[category(definition)],...cells])
  }
  const attempts = []
  let blanksOnly = true
  for (const [name,run] of Object.entries(data.runs)) {
    const misses = run.rows.filter(r=>!passed(r))
    for (const r of misses) {
      const keys = r.answer ? Object.keys({...tasks[r.task].answer,...r.answer}).filter(k=>r.answer[k]!==tasks[r.task].answer[k]) : []
      if (!r.answer || keys.some(k=>r.answer[k]!==null || !Object.hasOwn(tasks[r.task].answer,k))) blanksOnly = false
      const reason = r.status==='timeout' ? 'Time limit' : r.status==='turn_limit' ? 'Turn limit' :
        !r.answer ? 'Invalid response' : keys.join(', ')
      attempts.push([names[name],titles[r.task],labels[r.arm],reason])
    }
  }
  return [
    '# Git and Lorebin on 30 Lorebin questions',
    'Sonnet and Terra answered correctly in '+ratio(overall.git)+' attempts with Git history, '+ratio(overall.lorebin)+' with Lorebin records and no Git history, and '+ratio(overall.records)+' with both. Each answer had to get every field right. Each task ran once per model and setup. The [build used in every session](README.md#limits-of-this-comparison) reported `'+data.fixture.version+'`.',
    'These were read-only questions about one project. They tested code review, investigations and the recovery of past measurements. The [earlier study](../history/RESULTS.md) also tested code changes.',
    '![Tasks passed, median tool calls, median seconds and input tokens by model and setup](../../../website/assets/project.svg)',
    'The medians cover only tasks the model passed in all three setups. Compare bars within one model and metric. Input tokens are totals for all 30 questions.',
    '## Where the scores changed',
    table(['Question type',...Object.values(labels)],breakdown),
    'For the four questions with missing information, the agent had to report null for each unsupported value and recover any requested value that did exist.',
    '## Recovering past measurements',
    'The six measurement questions ask for earlier experimental results. Some values appear only in project records. For example, the [spelling correction experiment](../../../.lorebin/records/8f7nw2bfyc40/RECORD.md) recovered eight incomplete searches but pushed a useful result out of first place in three cases. Each model had to recover both outcomes.',
    'Totals here include all six attempts per model and setup, including unsuccessful searches.',
    table(['Model','Setup','Passed','Total calls','Total seconds','Input tokens'],measurements),
    'Input tokens include cached input. On the other 24 questions, the token totals of the two setups with records were within '+spread(data)+'% of the Git setup for each model.',
    '## Same questions, different outcomes',
    table(['Model','From','To','Both passed','Gained','Lost','Neither passed'],changes),
    'A gain means only the second setup passed. A loss means only the first passed. A single pair cannot establish why the answer changed.',
    '## Time and calls on shared successes',
    'For each model, these medians cover only the questions it answered correctly in all three setups. Times include tool execution and model latency. They exclude preparing the checkout and indexing the records. Compare a model with itself because the clients group operations differently.',
    table(['Model','Setup','Shared questions','Median calls','Median seconds'],pairs),
    '## All attempts',
    'Totals include wrong answers and sessions that reached a limit. A limit counts as a failure even if an earlier message contained an answer.',
    table(['Model','Setup','Passed','Timeouts','Turn limits','Total calls','Total seconds','Input tokens','Output tokens'],all),
    'The client denied '+denials[0]+' requests from Sonnet with Git, '+denials[1]+' with Lorebin and '+denials[2]+' with both. These requests count toward the totals. The clients count tokens differently, so compare a model with itself.',
    '## Use of project records',
    'The first column of counts includes explicit attempts to run a memory lookup or access a record path. The second counts attempts to run Lorebin review on the ten pending patches. These counts cannot establish that the agent read or used the result. An agent without the records can follow a documentation link to a missing path.',
    table(['Model','Setup','Lookups','Patch reviews'],use),
    '## Results by question',
    'Within each cell Sonnet appears first and Terra second. P means a pass, F a wrong or invalid answer, T a timeout and L a turn limit.',
    table(['Question','Type',...Object.values(labels)],taskRows),
    ...(attempts.length ? ['## Misses',blanksOnly ? 'Every missed field was a value the model left unknown by reporting null. All the numbers the models supplied matched the key.' : 'The final column identifies fields that differed from the key or the reason the answer could not be scored.',table(['Model','Question','Setup','Fields or reason'],attempts)] : []),
    'See the [task descriptions and answer key](cases.cjs), [individual results](results.json) and [method and limitations](README.md).'
  ].join('\n\n')+'\n'
}

function render(data,out) {
  const chart = require('./chart.cjs')
  fs.mkdirSync(out)
  write(path.join(out,'RESULTS.md'),report(data))
  write(path.join(out,'results.json'),JSON.stringify(data,null,2)+'\n')
  for (const narrow of [false,true]) write(path.join(out,narrow?'project-mobile.svg':'project.svg'),chart(data,narrow))
}

if (require.main===module) {
  const {values} = parseArgs({options:{base:{type:'string'},collect:{type:'string'},out:{type:'string'}}})
  assert(values.out && Boolean(values.base)===Boolean(values.collect),'Use --out NEW_DIR [--base FIXTURE --collect PRIVATE_RUNS]')
  const data = values.collect ? collect(path.resolve(values.base),path.resolve(values.collect)) : JSON.parse(read(path.join(__dirname,'results.json')))
  render(data,path.resolve(values.out))
}

module.exports = {titles,report,render}
