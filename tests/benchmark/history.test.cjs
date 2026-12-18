const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const {isolated} = require('./history/isolate.cjs')
const {models} = require('./sessions/client.cjs')
const {cases,snapshots} = require('./history/fixture.cjs')
const {schedule} = require('./history/run.cjs')
const {grade,scope} = require('./history/checks.cjs')
const {report,compare,stats,serialize} = require('./history/report.cjs')
const chart = require('./history/chart.cjs')
const read = file=>fs.readFileSync(path.resolve(__dirname,'history',file),'utf8')

test('Pi launches through the platform write restrictions and requires a prepared trial', t => {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(),'history-')))
  t.after(()=>fs.rmSync(dir,{recursive:true,force:true}))
  const env = {PATH:process.env.PATH}
  assert.throws(()=>isolated(dir,'pi',env))
  fs.mkdirSync(path.join(dir,'project','.git'),{recursive:true})
  if (!['darwin','linux'].includes(process.platform)) {
    assert.throws(()=>isolated(dir,'pi',env))
    return
  }
  const command = isolated(dir,'pi',env)
  assert.equal(command.at(-1),'pi')
  if (process.platform==='darwin') {
    assert.equal(command[0],'/usr/bin/sandbox-exec')
    assert(command[2].includes('(deny file-write*)'))
    assert(command[2].includes('(allow file-write* (subpath '+JSON.stringify(dir)+')'))
    assert.equal(env.PATH.split(path.delimiter)[0],path.join(dir,'bin'))
  } else {
    assert.deepEqual(command.slice(0,6),['bwrap','--die-with-parent','--unshare-pid','--ro-bind','/','/'])
    const bind = command.indexOf('--bind')
    assert.deepEqual(command.slice(bind+1,bind+3),[dir,dir])
  }
})

test('each client gets the same four tasks with both setups and balanced first attempts', () => {
  for (const name of Object.keys(models)) {
    const jobs = schedule(name)
    assert.equal(jobs.filter((j,i)=>i%2===0 && j.arm==='git').length,2)
    for (const task of Object.keys(cases)) {
      const pair = jobs.filter(j=>j.task===task)
      assert.deepEqual(pair.map(j=>j.arm).sort(),['git','lorebin'])
      assert.equal(pair[0].seconds,pair[1].seconds)
      assert.match(snapshots[task],/^[a-f0-9]{40}$/)
    }
  }
})

test('investigations require every answer and leave the checkout clean', () => {
  const row = {status:'ok',task:'audit',result:cases.audit.expected,changed:[]}
  assert(grade(row))
  assert(!grade({...row,result:{...row.result,correct:null}}))
  assert(!grade({...row,result:{...row.result,previous:15}}))
  assert(!grade({...row,status:'timeout'}))
  assert(!grade({...row,changed:[' M README.md']}))
})

test('a patch must stay in scope and pass the suite, independent checks and regression test', () => {
  const checks = {suite:true,private:true,regression:true}
  const row = {status:'ok',task:'weak',changed:[' M src/index.zig',' M tests/memory.sh'],checks}
  assert(grade(row))
  assert(!grade({...row,status:'timeout'}))
  for (const key of Object.keys(checks)) assert(!grade({...row,checks:{...checks,[key]:false}}))
  assert(!scope({...row,changed:row.changed.slice(1)}))
  assert(!scope({...row,changed:[...row.changed,'?? unrelated.txt']}))
  assert(!scope({...row,task:'noise'}))
  assert(scope({...row,task:'noise',changed:[' M tests/benchmark/summary.cjs',' M tests/benchmark/summary.test.cjs']}))
})

test('timeouts retain calls and elapsed time and exclude the pair from efficiency totals', () => {
  const rows = schedule('sonnet').map(job=>({...job,status:'ok',calls:3,ms:100,
    result:cases[job.task].expected,changed:[]}))
  Object.assign(rows[0],{status:'timeout',ms:180000,calls:9})
  const [git,withRecords] = compare(rows)
  assert.equal(git.all.ms,180300)
  assert.equal(git.all.calls,18)
  assert.equal(git.all.passed,1)
  assert.equal(withRecords.all.passed,2)
  assert.equal(git.paired.calls,3)
  assert.equal(git.paired.ms,100)
  assert.deepEqual(git.paired,withRecords.paired)
})

test('public reports omit usage while preserving exact audit scores', () => {
  const row = {status:'ok',task:'audit',changed:[],ms:10,calls:2,input:20,output:5,cached:4,written:2,usd:1}
  const rows = [cases.audit.expected,{...cases.audit.expected,tokens:0}].map(result=>({...row,result}))
  const exported = serialize({inputs:{},runs:{sonnet:{manifest:{},rows}}})
  assert.doesNotMatch(exported,/"(input|output|cached|written|usd|tokens)"/)
  const saved = JSON.parse(exported).runs.sonnet.rows
  assert.equal(stats([saved[0]]).passed,1)
  assert.equal(stats([saved[1]]).passed,0)
})

test('the public rows reproduce both figures and the report and reject a broken pairing', () => {
  const data = JSON.parse(read('results.json'))
  assert.equal(serialize(data),read('results.json'))
  assert.doesNotMatch(report(data)+chart(data)+chart(data,true),/token|cached input/i)
  assert.equal(report(data),read('RESULTS.md'))
  assert.equal(chart(data),read('../../../website/assets/history.svg'))
  assert.equal(chart(data,true),read('../../../website/assets/history-mobile.svg'))
  data.runs.terra.rows[0].prompt = 'different task'
  assert.throws(()=>report(data))
  const incomplete = JSON.parse(read('results.json'))
  incomplete.runs.blablador.rows.pop()
  assert.throws(()=>report(incomplete))
})
