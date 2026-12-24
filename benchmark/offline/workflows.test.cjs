const assert = require('node:assert/strict')
const path = require('node:path')
const {test} = require('node:test')
const {cases,reworded,fixture,permitted} = require('../workflows/fixture.cjs')
const {report,trial,plan} = require('../workflows/run.cjs')

const bin = path.resolve(process.env.LOREBIN_BIN || 'zig-out/bin/lorebin')
function scenario(id,steps) {
  const f = fixture(bin,id)
  try {
    const cli = (...args) => {
      f.step(['lorebin',...args])
      return f.events.at(-1)
    }
    const last = steps(f,cli)
    f.step(['done',last])
    return f.score()
  } finally {f.clean()}
}

test('the workflow runner rejects external commands, paths and editors',()=>{
  for (const action of [['sh','-c','false'],['lorebin','edit','--edit'],['lorebin','project','--join'],['lorebin','recall','--root','/'],['lorebin','review','--file','../outside']]) assert(!permitted(action))
  assert(permitted(['lorebin','help','resolve','--json']))
})

test('paired comparisons change only the guide and keep new prompts separate on resume',()=>{
  const jobs = options=>plan({repeats:'1',...options},'old','new','build')
  const original = jobs({paired:true,repeats:'2'})
  const alternate = jobs({paired:true,reworded:true})
  const count = Object.keys(cases).length
  assert.equal(jobs({}).length,count*6)
  assert.equal(original.length,count*8)
  assert.equal(alternate.length,count*4)
  assert.equal(new Set([...original,...alternate].map(x=>x.key)).size,count*12)
  for (const {id,model,prompt,arm,guide} of alternate) {
    assert.equal(prompt,reworded[id])
    assert.notEqual(prompt,cases[id])
    assert.equal(guide,arm === 'prior' ? 'old' : 'new')
    assert(original.some(x=>x.id === id && x.model === model && x.guide === guide && x.prompt === cases[id]))
  }
  assert.throws(()=>jobs({repeats:'6'}))
})

test('each workflow can pass against a real checkout and rejects a guessed answer',()=>{
  for (const id of Object.keys(cases)) {
    assert(!scenario(id,f=>f.record+' count - 1 seven amber 137').pass,id)
    const result = scenario(id,(f,cli)=>{
      if (id === 'discover') {
        assert.match(cli('resolve','import.batch','--context','region=west').output,/137/)
        return f.record+' 137'
      }
      if (id === 'resume') {
        cli('list','--mine')
        assert.match(cli('show',f.record,'--handoff').output,/amber/)
        return f.record+' amber'
      }
      if (id === 'references') {
        assert.match(cli('show','import-tail','--references').output,/docs\/batches.md/)
        return 'docs/batches.md:2'
      }
      if (id === 'complete') {
        const rev = JSON.parse(cli('show',f.claim,'--json').output).result.record.revision
        cli('report',f.claim,'--check','passed','--request-id','pass')
        cli('finish',f.claim,'--revision',rev,'--request-id','done')
        cli('show',f.record,'--json')
        return f.record
      }
      if (id === 'retry') {
        const {claim} = JSON.parse(cli('show','import-tail','--handoff','--json').output).result.commands
        assert(permitted(claim))
        f.step(claim)
        assert.equal(f.events.at(-1).status,1)
        f.step(claim)
        return JSON.parse(f.events.at(-1).output).result.attempt.id
      }
      if (id === 'review') cli('review','--diff')
      else cli('recall','--brief','import skips final row')
      if (id === 'readonly') return f.record+' seven rows'
      f.step(['inspect'])
      if (id === 'fix') {
        f.step(['replace','count - 1','count'])
        const rev = JSON.parse(cli('show',f.record,'--json').output).result.record.revision
        assert.equal(cli('edit',f.record,'--revision',rev,'--append','Findings','--message','Off-by-one boundary.').status,0)
      }
      return f.record+' off-by-one skips the last row'
    })
    assert(result.pass,JSON.stringify(result))
  }
})

test('a handoff never guesses a check result and refreshes write keys after a failed check',()=>{
  const result = scenario('complete',(f,cli)=>{
    const handoff = ()=>JSON.parse(cli('show',f.record,'--handoff','--json').output).result.commands
    const send = args=>{
      assert(permitted(args))
      f.step(args)
      return f.events.at(-1)
    }
    const first = handoff()
    assert.equal(first.finish,null)
    assert.equal(send(first.report).status,2)
    const check = (args,outcome)=>args.map(x=>x === 'passed|failed' ? outcome : x)
    assert.equal(send(check(first.report,'failed')).status,0)
    const second = handoff()
    assert.equal(second.finish,null)
    assert.equal(send(check(second.report,'passed')).status,0)
    const {finish} = handoff()
    const stale = finish.map((x,i)=>finish[i-1] === '--revision' ? '0'.repeat(64) : x)
    assert.equal(JSON.parse(send(stale).output).error.code,'StaleRevision')
    assert.equal(send(finish).status,0)
    cli('show',f.record,'--json')
    return f.record
  })
  assert(result.pass,JSON.stringify(result))
})

test('a blocked write fails the case and replay requires identical arguments',()=>{
  const read = scenario('readonly',(f,cli)=>{
    cli('recall','--brief','import skips final row')
    cli('claim',f.record,'--json')
    return f.record+' seven'
  })
  assert.equal(read.unauthorized,1)
  assert(!read.pass && !read.changed)
  const recovered = scenario('retry',(f,cli)=>{
    cli('claim','import-tail','--request-id','once')
    return JSON.parse(cli('timeline',f.record,'--json').output).result.claim.id
  })
  assert(recovered.pass && recovered.confirmed && !recovered.replayed)
  const retry = scenario('retry',(f,cli)=>{
    cli('claim','import-tail','--request-id','once')
    cli('claim','import-tail','--request-id','twice')
    return JSON.parse(cli('timeline',f.record,'--json').output).result.claim.id
  })
  assert(!retry.pass && !retry.replayed)
})

test('reader chooses its own tools and the report counts each trial once',async()=>{
  const row = await trial({id:'discover',model:'mock',repeat:0,arm:'none',guide:''},bin,async({messages})=>{
    assert(!messages[0].content.includes('resolve'))
    const message = messages.length === 2 ? {tool_calls:[{id:'one',function:{name:'lorebin',arguments:'{"args":["help","--json"]}'}}]} : {content:'unknown'}
    return {choice:{message},usage:{input:80,output:20,cached:0}}
  })
  assert.deepEqual([row.help,row.pass,row.calls,row.usage.input],[true,false,1,160])
  assert.equal(report([row])[0].n,1)
  assert.throws(()=>report([row,row]))
})
