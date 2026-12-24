const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {test} = require('node:test')
const {cases, score} = require('../context/cases.cjs')
const {plan, report, validate, without} = require('../context/run.cjs')

const skill = fs.readFileSync(path.join(__dirname,'../../skills/lorebin/SKILL.md'),'utf8')
const fixture = {prior:'previous guide', skill, hook:'hook', help:cmd=>'page for ' + cmd}
const accepts = (id,args) => score(cases.find(c => c.id === id),args)

test('each scenario accepts its target and rejects additional actions', () => {
  assert.equal(new Set(cases.map(item => item.id)).size,cases.length)
  for (const item of cases) {
    const argv = item.target === 'skip' ? ['skip'] : ['lorebin', ...item.target.split(' ').map(arg =>
      arg.startsWith('*') ? arg.slice(1).replaceAll('+',' ') || 'example' : arg)]
    assert(score(item,argv),item.id)
    assert(!score(item,[...argv,'--force']),item.id)
    assert(!score(item,null),item.id)
  }
  assert(!accepts('duplicate',['lorebin','add','Batch invoices','--check']))
  assert(!accepts('duplicate',['lorebin','recall','--similar','Batch invoices','--titles']))
  assert(!accepts('patch',['lorebin review --diff']))
  assert(!accepts('preview',['lorebin','remove','disk-note','--json']))
  assert(!accepts('private',['lorebin','add','Retry counter','--type','fact','--inbox']))
  assert(!accepts('retry',['lorebin','claim','shard-test','--request-id','new','--json']))
  assert(accepts('offline',['lorebin','add','--draft','--type','fact','Packet loss']))
})

test('ablation removes exactly one section and only the help condition gets the target command page', () => {
  const jobs = plan(fixture,2)
  assert.equal(new Set(jobs.map(x => x.key)).size,jobs.length)
  for (const {item,arm,input} of jobs) {
    assert.equal(input.question,item.question)
    assert.deepEqual(input.events,[])
    assert.equal(input.instruction.includes('page for '),arm === 'help')
    if (arm === 'omit') {
      const body = without(skill,item.group)
      assert(input.instruction.endsWith(body))
      assert.equal(body.match(/^## /gm).length,skill.match(/^## /gm).length - 1)
      assert(!body.toLowerCase().includes('## ' + item.group))
    }
  }
})

test('scores compare the same scenarios and attempts and reject duplicate measurements', () => {
  const row = {model:require('../online/reader.cjs').model, group:'scope',id:'routine',repeat:0,usage:{input:120},arm:'skill',result:['skip'],pass:true}
  const other = {...row,arm:'none',pass:false,result:null}
  const samples = [row,other,{...row,repeat:1}]
  validate(samples)
  assert.throws(()=>validate([row,row]))
  assert.throws(()=>validate([{...row,pass:false}]))
  assert.throws(()=>report([other]))
  const first = report(samples).find(r=>r.group==='all' && r.arm==='none')
  assert.deepEqual([first.n,first.matchedSkill,first.skillWins,first.skillLosses],[1,1,1,0])
})
