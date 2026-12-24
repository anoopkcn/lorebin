const assert = require('node:assert/strict')
const path = require('node:path')
const {test} = require('node:test')
const {cases,fixture,permitted} = require('../workflows/fixture.cjs')
const {report,trial} = require('../workflows/run.cjs')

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
        const claim = () => cli('claim','import-tail','--request-id','once','--json')
        assert.equal(claim().status,1)
        return JSON.parse(claim().output).result.id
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
