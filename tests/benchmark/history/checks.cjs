const assert = require('node:assert/strict')
const path = require('node:path')
const fs = require('node:fs')
const {isDeepStrictEqual} = require('node:util')
const {command,cases} = require('./fixture.cjs')

function noise(project) {
  const load = file => require(path.join(project,file+'.cjs'))
  const {suite,digest} = load('benchmark/suite')
  const {manifest} = load('benchmark/run')
  const {summarize} = load('benchmark/report')
  const {summary,render} = load('tests/benchmark/summary')
  const {typoSuite} = load('tests/benchmark/measure')
  const {mkdtempSync} = fs
  const scratch = mkdtempSync(path.join(path.dirname(project),'probes-'))
  for (const n of [0,3,16]) {
    function replay(data) {
      let left = n
      const rows = data.cases.map(item=>({id:item.id,hits:item.sets[0],stdout:'',bytes:12,
        unrelated:item.variant==='base' ? {id:item.id,hits:left-- > 0 ? [1,2] : []} : undefined})).reverse()
      const info = manifest(data,'rank','probe',{external:true, predictions:digest(rows)})
      return {data,rank:summarize(data,{manifest:info,rows})}
    }
    const dir = path.join(scratch,String(n))
    fs.mkdirSync(dir)
    const result = summary(replay(suite()),replay(typoSuite(dir)))
    assert.equal(result.unrelated.nonempty,n)
    assert.equal(result.unrelated.irrelevant,2*n)
    assert.deepEqual(result.unrelated.empty,[16-n,16])
    const lines = render(result).split('## Knowledge gaps')[1].trim().split('\n')
    const column = lines[0].split('|').map(v=>v.trim()).indexOf('Unrelated with hits')
    assert(column>0)
    assert.equal(lines[2].split('|')[column].trim(),String(n))
  }
}

function weak(project) {
  const bin = path.join(project,'zig-out/bin/lorebin')
  const dir = fs.mkdtempSync(path.join(path.dirname(project),'checks-'))
  const cli = (...args) => command(dir,bin,args).trim()
  const run = (...args) => JSON.parse(cli(...args,'--json')).result
  cli('init')
  const a = cli('remember','Gateway replicas','--file','deploy.json')
  const b = cli('remember','Snapshot policies')
  const query = 'remote storage hosts replicas'
  const miss = run('recall',query)
  assert.equal(miss.empty_store,false)
  assert.equal(miss.omitted,0)
  assert.deepEqual(miss.matches,[])
  assert.equal(run('recall','replica replicas remote storage').matches.length,0)
  assert.equal(run('recall','remote storage hosts replicas snapshot','--limit','1').matches.length,1)
  assert.equal(run('recall','remote storage hosts replicas snapshot throughput budget').matches.length,0)
  assert(run('recall','remote storage hosts replicas gateway snapshot budget').matches.length)
  assert.equal(run('recall','remote hosts replicas').matches[0].record.id,a)
  assert.equal(run('recall','remote hosts storage '+b).matches[0].record.id,b)
  assert.equal(run('recall',query,'--file','deploy.json').matches[0].record.id,a)
  assert.equal(run('search','--local',query).matches[0].record.id,a)
}

function scope(row) {
  const changed = row.changed.map(line=>line.slice(3))
  if (cases[row.task].expected) return !changed.length
  if (row.task==='noise') return isDeepStrictEqual(changed.sort(),['tests/benchmark/summary.cjs','tests/benchmark/summary.test.cjs'])
  return changed.includes('tests/memory.sh') && changed.length>1 &&
    changed.every(file=>file==='tests/memory.sh' || /^src\/[^/]+\.zig$/.test(file))
}

function grade(row) {
  if (row.status!=='ok' || !scope(row)) return false
  if (cases[row.task].expected) return isDeepStrictEqual(row.result,cases[row.task].expected)
  return row.checks.suite && row.checks.private && row.checks.regression
}

if (require.main===module) {
  const [task,project] = process.argv.slice(2)
  assert(['weak','noise'].includes(task))
  const check = {weak,noise}[task]
  check(path.resolve(project))
}
module.exports = {grade,scope}
