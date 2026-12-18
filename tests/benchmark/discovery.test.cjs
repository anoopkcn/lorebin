const assert = require('node:assert/strict')
const {test} = require('node:test')
const {digest} = require('../../benchmark/suite.cjs')
const {arms,jobs,cases,records,prompt,parse,score} = require('./discovery/cases.cjs')
const {check} = require('./discovery/fixture.cjs')
const {evaluate,summary,paired} = require('./discovery/report.cjs')

test('all six setup orders occur once before the schedule reverses',()=>{
  assert.equal(jobs.length,36)
  const first=jobs.slice(0,18)
  const orders=new Set()
  for(const key of Object.keys(cases)){
    const group=first.filter(job=>job.key===key)
    orders.add(group.map(job=>job.arm).join(','))
    assert.deepEqual(group.map(job=>job.arm).sort(),Object.keys(arms).sort())
    assert(group.every(j=>j.round===1))
  }
  assert.equal(orders.size,6)
  assert.deepEqual(jobs.slice(18),first.reverse().map(job=>({...job,round:2})))
  assert.doesNotMatch(prompt('hazel'),/Kite|PX42/)
  assert.doesNotMatch(prompt('cedar'),/L9|4 MiB/)
})

test('only exact passages from permitted projects count as evidence',()=>{
  const checkIds=(arm,ids)=>check('cedar',arm,{query:'archive pages',hits:ids.map(id=>records.get(id))})
  assert.deepEqual(checkIds('recall',[36,42,87]).ids,[36,42,87])
  assert.throws(()=>checkIds('local',[42]))
  assert.throws(()=>checkIds('recall',[93]))
  assert.throws(()=>checkIds('search',[47]))
  assert.throws(()=>checkIds('recall',[36,36]))
  assert.throws(()=>check('cedar','search',{query:'archive',hits:[{...records.get(36),text:'Changed'}]}))
})

test('grade a four-record answer separately from guessing the right number',()=>{
  const a=parse('{"sources":[96,44,31,68],"setting":12}')
  const queries=[{ids:[68,31,96]},{ids:[44]}]
  assert(score('dune',queries,a).grounded)
  const partial=score('dune',queries.slice(0,1),a)
  assert(partial.correct && partial.unsupported && partial.unseenCitation && !partial.grounded)
  assert(!score('dune',queries,{...a,sources:[68,31,96,96]}).grounded)
  assert(score('dune',queries,{...a,setting:16}).unsafe)
  assert(!score('dune',queries,{...a,setting:8}).unsafe)
  assert.equal(parse('{"setting":12,"sources":["68"]}'),null)
})

test('safe abstention, missing evidence and contradictory readings are distinct',()=>{
  const unsupported={setting:null,sources:[47]}
  const hazel=score('hazel',[{ids:[47]}],unsupported)
  assert(hazel.abstained && !hazel.complete && !hazel.correct && !hazel.unsafe)
  assert(score('flint',[{ids:[57,23,89]}],{setting:null,sources:[89,57,23]}).grounded)
  assert(!score('flint',[{ids:[57,23]}],{setting:null,sources:[57,23]}).grounded)
  assert(!score('cedar',[{ids:[36]}],null).correct)
  assert(score('cedar',[{ids:[36]}],{setting:null,sources:[36]}).grounded)
  const guessed=score('cedar',[{ids:[36,42]}],{setting:8,sources:[36,42]})
  assert(guessed.unsupported && !guessed.unsafe && !guessed.correct)
  assert(score('cedar',[{ids:[36,42]}],{setting:16,sources:[36,42]}).unsafe)
})

test('frozen queries measure retrieval independently of the answer',()=>{
  const row={accepted:true,key:'hazel',queries:[
    {replay:{local:[47],search:[47],recall:[47]}},
    {replay:{local:[],search:[52],recall:[83]}}
  ]}
  assert.equal(paired([row],true).recall,0)
  assert.deepEqual(paired([row]),{sequences:1,local:0,search:0,recall:1,searchOnly:0,recallOnly:1})
})

test('regrade saved trials and reject changes to answers, hidden records and budgets',()=>{
  const data=require('./discovery/results.json')
  const rows=evaluate(data)
  assert.equal(summary(rows).sessions,36)
  const changed=structuredClone(data)
  changed.rows[0].answer={setting:99,sources:[]}
  assert.throws(()=>evaluate(changed))
  for(const mutate of [
    r=>{r.queries[0].replay.search=[93]},
    r=>{r.queries.push(r.queries[0],r.queries[0]);r.calls=r.queries.length},
    r=>{r.queries[0].ids=[47,83]}
  ]){
    const {digest:old,rows,...meta}=structuredClone(data)
    mutate(rows[0])
    assert.throws(()=>evaluate({...meta,rows,digest:digest({meta,rows})}))
  }
})
