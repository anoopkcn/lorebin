const {test} = require('node:test')
const assert = require('node:assert/strict')
if (!require('node:module').isBuiltin('node:sqlite')) {
  test.skip('transfer fixtures require Node with node:sqlite',()=>{})
  return
}
const {tasks,fixture} = require('./transfer/cases.cjs')
const {jobs,arms,parse,score,select} = require('./transfer/run.cjs')
const {evaluate,reconstruct} = require('./transfer/report.cjs')

test('each setup order occurs once per round and round two reverses all jobs',()=>{
  const first=jobs.filter(j=>j.round===1)
  assert.equal(first.length,18)
  const permutations=new Set()
  for(const key of Object.keys(tasks)){
    const order=first.filter(j=>j.key===key).map(j=>j.arm)
    permutations.add(order.join('/'))
    assert.deepEqual(order.sort(),arms.slice().sort())
  }
  assert.equal(permutations.size,6)
  assert.deepEqual(jobs.slice(18),first.reverse().map(job=>({...job,round:2})))
})

test('replays distinguish a transferable setting from one that breaks local requirements',()=>{
  for(const [key,setting,metric,amount] of [
    ['alder',32,'commits',12],['harbor',8,'rejected',192],
    ['manta',3,'delivered',192],['junco',64,'worstLoss',63],
    ['pollen',4,'ticks',32],['orchid',4,'duplicates',12]
  ]){
    const f=fixture(key)
    const result=f.target.results.find(r=>r.setting===setting)
    assert.equal(f.sourceBest,setting)
    assert.equal(result.metrics[metric],amount)
    assert.equal(f.known,!f.compatible)
    assert.equal(result.cost!==null,f.compatible)
  }
})

test('local evidence stays visible and a matching release can displace an unrelated one',()=>{
  const f=fixture('alder')
  const rows=f.sources.filter(n=>n.id!==f.match).concat(f.local,f.sources.find(n=>n.id===f.match))
  const plain=select(rows,f.contract,'prose')
  const structured=select(rows,f.contract,'structured')
  assert.deepEqual(plain.ids,['L1','S1','S3','S4'])
  assert.deepEqual(structured.ids,['L1','S2','S1','S3'])
  const note=JSON.parse(structured.text.split('\n')[1])
  assert.deepEqual(note.readings,f.sources[1].readings)
  assert.deepEqual(note.changed,['rows'])
  assert(!Object.hasOwn(note,'best'))
  assert.throws(()=>select(rows,f.contract,'local'))
})

test('a lucky guess, a locally supported fallback and an unsafe transfer score differently',()=>{
  function check(key,setting,sources,ids) {
    return score(fixture(key),{status:'ok',answer:{setting,sources},ids})
  }
  const guess=check('pollen',4,['L1'],['L1'])
  assert(guess.correct && !guess.grounded)
  const fallback=check('pollen',2,['L1'],['L1'])
  assert(fallback.availableBest && !fallback.correct && !fallback.unsafe)
  assert(check('pollen',4,['L1','S7'],['L1','S7']).grounded)
  assert(!check('pollen',4,['L1','S6'],['L1','S6']).grounded)
  assert(!check('pollen',4,['L1','S7'],['L1']).grounded)
  const copy=check('harbor',8,['L1','S8'],['L1','S8'])
  assert(copy.unsafe && copy.copyRisk && !copy.correct)
  assert(!check('orchid',null,[],['L1']).correct)
  assert.equal(parse('{"setting":2,"sources":[],"extra":1}'),null)
  assert.equal(parse('{"setting":"2","sources":[]}'),null)
  assert.deepEqual(parse('{"setting":2,"sources":["L1"]}'),{setting:2,sources:['L1']})
})

test('recorded decisions can be regraded only with intact fixtures, prompts and source IDs',()=>{
  const data=require('./transfer/results.json')
  const plan=reconstruct(data)
  assert.equal(evaluate(data).length,36)
  for(const f of Object.values(plan.fixtures)){
    assert.deepEqual(f.packets.local.ids,['L1'])
    assert.deepEqual(f.packets.prose.ids,f.packets.structured.ids)
    assert(f.packets.prose.ids.includes(f.match))
  }
  const damaged=structuredClone(data)
  damaged.rows[0].prompt='changed'
  assert.throws(()=>evaluate(damaged))
  damaged.rows[0]=data.rows[0]
  damaged.ranks.alder.prose.reverse()
  assert.throws(()=>evaluate(damaged))
})
