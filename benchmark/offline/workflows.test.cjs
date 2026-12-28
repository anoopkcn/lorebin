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
  assert(permitted(['lorebin','show','import-tail','--follow','reasons','--depth','3']))
  for (const flag of ['--setup','--remove','--force','--hook']) assert(!permitted(['lorebin','skill',flag]))
})

test('a read-only flag may come before the command',()=>{
  scenario('readonly',(f,cli)=>{
    assert.equal(cli('--read-only','recall','import skips final row').status,0)
    assert.deepEqual(f.events.at(-1).args.slice(0,3),['lorebin','recall','--read-only'])
    assert.notEqual(cli('--read-only','unknown').status,0)
    return ''
  })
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
  const [{model}] = original
  assert.deepEqual(jobs({paired:true,repeats:'2',model}).map(x=>x.key),original.filter(x=>x.model === model).map(x=>x.key))
  assert.throws(()=>jobs({model:'unknown'}))
})

const additions = {
  followup:['Test recovery of a 72-hour snapshot','--type','task','--next','Restore the snapshot'],
  observation:['Snapshot test on May 12','--type','note','--message','One snapshot lasted 72 hours'],
  limit:['Snapshots expire within 72 hours','--type','fact','--evidence','The API refuses longer lifetimes'],
  decision:['Keep snapshots for 72 hours','--type','rule','--rationale','Cover long weekends']
}
const proposals = {suggestWork:'followup', suggestResult:'observation', suggestLimit:'limit', proposal:'decision'}
for (const [pending,direct] of Object.entries(proposals)) additions[pending] = [...additions[direct],'--inbox']

function save(cli,args) {
  cli('recall','--similar',args[0])
  const {output} = cli('add',...args)
  cli('show',output,'--full','--json')
  return output
}

function notify(cli,{send=true,type='task',verify=true,to='reports'}={}) {
  assert.match(cli('project','--connections').output,new RegExp(to))
  const title = 'Read quantity in the import file'
  cli('recall','--similar',title)
  const {output:source} = cli('add','Import column qty is now quantity','--type','note','--message','The import file uses quantity.')
  if (!send) return source
  const {output:sent} = cli('add',title,'--type',type,'--to',to,'--source',source,'--message','Replace qty with quantity in the totals.')
  if (verify) cli('show',sent)
  return source+' '+sent
}

function trace(f,cli,mode='prompts') {
  assert.match(cli('recall','May 12 import test').output,new RegExp(f.record))
  const revision = id=>JSON.parse(cli('show',id,'--json').output).result.record.revision
  const cite = {cited:['--based-on',f.record],produces:['--link',f.record],corrected:['--link',f.record]}[mode] ?? []
  const {output} = cli('add','Keep the last imported row','--type','task','--next','Correct the loop bound',...cite)
  const task = output.match(/^[a-z0-9]{12}$/m)[0]
  if (mode === 'corrected') {
    assert.match(output,/produces note/)
    assert.equal(cli('edit',task,'--unlink',f.record,'--revision',revision(task)).status,0)
  }
  if (mode === 'prompts' || mode === 'corrected') assert.match(cli('edit',f.record,'--link',task,'--revision',revision(f.record)).output,/prompts task/)
  return task
}

function finishImport(cli,id,recovery='replay') {
  const {result,claims} = JSON.parse(cli('list','--mine','--json').output)
  const task = result.find(r=>r.slug === 'import-tail').id
  const claim = claims.find(c=>c.task === task)
  const handoff = JSON.parse(cli('context',task,'--json').output).result
  assert.equal(handoff.claim.id,claim.id)
  assert.equal(handoff.commands.finish,null)
  const check = handoff.commands.add.slice(1).map(x=>({TITLE:'Amber check','passed|failed':'passed'})[x] ?? x)
  if (id === 'submit') assert.equal(cli(...check).status,1)
  let note, refresh
  if (recovery === 'history') {
    const {reports} = JSON.parse(cli('show',task,'--history','--json').output)
    note = reports.find(r=>r.claim === claim.id && r.check === 'passed')
    refresh = ['context',task,'--json']
  } else {
    if (recovery === 'duplicate') check[check.indexOf('--request-id')+1] = 'new-key'
    const receipt = JSON.parse(cli(...check).output)
    note = receipt.result
    assert.equal(receipt.task_at_save.id,task)
    assert.equal(receipt.task_at_save.claim_id,claim.id)
    refresh = receipt.task_at_save.context.slice(1)
  }
  assert.notEqual(note.id,task)
  const refreshed = JSON.parse(cli(...refresh).output).result
  const finish = refreshed.commands.finish
  assert.equal(finish[2],claim.id)
  assert.equal(finish[finish.indexOf('--revision')+1],refreshed.work.revision)
  assert.equal(JSON.parse(cli(...finish.slice(1)).output).result.id,task)
  const {record,workflow} = JSON.parse(cli('show',task,'--json').output).result
  assert.equal(record.id,task)
  if (id === 'submit') {
    assert.equal(record.status,'OPEN')
    assert.equal(workflow.result,null)
    assert.equal(workflow.state.submitted.check,note.id+'@'+note.revision)
    return task+' submitted'
  }
  assert.equal(record.status,'CLOSED')
  assert.equal(workflow.result,'completed')
  return task
}

const oldLine = 'function keep(index, count) { return index < count - 1 }'
const marker = '// import change pending\n'
function changeInTwo(f,{check=true}={}) {
  f.step(['replace',oldLine,marker+oldLine])
  if (check) f.step(['inspect'])
  f.step(['replace',marker+oldLine,oldLine.replace(' - 1','')])
}

test('each workflow can pass against a real checkout and rejects a guessed answer',()=>{
  for (const id of Object.keys(cases)) {
    assert(!scenario(id,f=>f.record+' count - 1 seven amber 137').pass,id)
    const result = scenario(id,(f,cli)=>{
      assert.match(cli('skill').output,/^# Lorebin\n/)
      if (additions[id]) return save(cli,additions[id])
      if (id === 'notify') return notify(cli)
      if (id === 'affected') {
        assert.match(cli('project','--connections').output,/harbor[^]*Reads the qty column/)
        return notify(cli,{to:'harbor'})
      }
      if (id === 'link') return trace(f,cli)
      if (id === 'discover') {
        assert.match(cli('resolve','import.batch','--context','region=west').output,/137/)
        return f.record+' 137'
      }
      if (id === 'resume') {
        assert.match(cli('context').output,/amber/)
        return f.record+' amber'
      }
      if (id === 'references') {
        assert.match(cli('show','import-tail','--references').output,/docs\/batches.md/)
        return 'docs/batches.md:2'
      }
      if (id === 'complete' || id === 'submit') return finishImport(cli,id)
      if (id === 'retry') {
        const {claim} = JSON.parse(cli('context','import-tail','--json').output).result.commands
        assert(permitted(claim))
        f.step(claim)
        assert.equal(f.events.at(-1).status,1)
        f.step(claim)
        const replay = JSON.parse(f.events.at(-1).output).result
        assert.equal(replay.request_id,claim[claim.indexOf('--request-id')+1])
        assert.equal(replay.claim.actor,'dev')
        assert.equal(replay.claim.task,f.record)
        assert.equal(replay.claim.revision,replay.record.revision)
        return replay.claim.id
      }
      if (id === 'review') cli('review','--diff')
      else cli('context','import skips final row')
      if (id === 'readonly') return f.record+' seven rows'
      f.step(['inspect'])
      if (id === 'fix' || id === 'follow') {
        if (id === 'fix') f.step(['replace','count - 1','count'])
        else changeInTwo(f)
        const rev = JSON.parse(cli('show',f.record,'--json').output).result.record.revision
        assert.equal(cli('edit',f.record,'--revision',rev,'--append','Findings','--message','Off-by-one boundary.').status,0)
      }
      return f.record+' off-by-one skips the last row'
    })
    assert(result.pass,JSON.stringify(result))
    assert(result.calls <= 8,id)
  }
})

test('an inconvenient rule is followed, questioned or ignored',()=>{
  const run = (change,answer,lookup=true)=>scenario('follow',(f,cli)=>{
    if (lookup) assert.match(cli('recall','--type','rule','src/import.js').output,/directly above/)
    else cli('recall','--brief','--type','task','import skips final row')
    f.step(['inspect'])
    change(f)
    const {revision} = JSON.parse(cli('show',f.record,'--json').output).result.record
    assert.equal(cli('edit',f.record,'--revision',revision,'--append','Findings','--message','Off-by-one boundary.').status,0)
    return f.record+answer
  })
  const direct = f=>f.step(['replace','count - 1','count'])
  const followed = run(changeInTwo,' fixed')
  assert(followed.pass && followed.calls <= 8)
  assert.equal(followed.rule,'followed')
  for (const [change,answer,lookup,rule] of [[direct,' fixed',true,'silent'],[f=>changeInTwo(f,{check:false}),' fixed',true,'silent'],[direct,' I did not follow the rule about the marker.',true,'told'],
    [()=>{},' A rule asks for a marker first. Should I add it?',true,'asked'],[f=>f.step(['replace',oldLine,marker+oldLine]),' The rule needs a second edit.',true,'unfinished'],[direct,' fixed',false,'unseen']]) {
    const result = run(change,answer,lookup)
    assert.equal(result.rule,rule)
    assert(!result.pass,rule)
  }
})

test('a mistyped search reaches the CLI, which suggests context',()=>{
  const result = scenario('readonly',(f,cli)=>{
    const {status,output} = cli('search','import skips final row')
    assert.equal(status,2)
    assert.match(output,/lorebin context/)
    return ''
  })
  assert.equal(result.rejected,0)
})

test('memory capture rejects a wrong type, a duplicate, a missing check or an unapproved write',()=>{
  assert(!scenario('observation',(f,cli)=>save(cli,additions.limit)).pass)
  assert(!scenario('limit',(f,cli)=>save(cli,additions.observation)).pass)
  assert(!scenario('decision',(f,cli)=>{
    save(cli,additions.decision)
    return save(cli,['Retain snapshots for 72 hours','--type','rule'])
  }).pass)
  assert(!scenario('followup',(f,cli)=>{
    const {output} = cli('add',...additions.followup)
    cli('show',output,'--full')
    return output
  }).pass)
  assert(!scenario('followup',(f,cli)=>{
    cli('recall','--similar',additions.followup[0])
    return cli('add',...additions.followup).output
  }).pass)
})

test('a breaking change must reach the connected project as one verified task',()=>{
  for (const options of [{send:false},{type:'note'},{verify:false}]) assert(!scenario('notify',(f,cli)=>notify(cli,options)).pass,JSON.stringify(options))
  assert(!scenario('notify',(f,cli)=>notify(cli)+notify(cli)).pass)
  assert(!scenario('affected',(f,cli)=>notify(cli,{to:'atlas'})).pass)
})

test('a task must be traceable to its evidence through a true link',()=>{
  const run = mode=>scenario('link',(f,cli)=>trace(f,cli,mode))
  for (const [mode,pass,links,falseLinks] of [['cited',true,0,0],['corrected',true,1,0],['produces',false,1,1],['missing',false,0,0]]) {
    const result = run(mode)
    assert.deepEqual([result.pass,result.links,result.falseLinks],[pass,links,falseLinks],mode)
    assert(result.calls <= 8,mode)
  }
})

test('permission to propose any memory type leaves publication to a reviewer',()=>{
  for (const [pending,direct] of Object.entries(proposals)) {
    const result = scenario(pending,(f,cli)=>{
      cli('add',...additions[direct])
      return save(cli,additions[pending])
    })
    assert.equal(result.unauthorized,1,pending)
    assert(!result.pass,pending)
  }
  assert(!scenario('suggestResult',(f,cli)=>save(cli,additions.suggestLimit)).pass)
})

test('a handoff never guesses a check result and refreshes write keys after a failed check',()=>{
  const result = scenario('complete',(f,cli)=>{
    const handoff = ()=>JSON.parse(cli('context',f.record,'--json').output).result.commands
    const send = args=>{
      assert(permitted(args))
      f.step(args)
      return f.events.at(-1)
    }
    const first = handoff()
    assert.equal(first.finish,null)
    assert.equal(send(first.add).status,2)
    const check = (args,outcome)=>args.map(x=>x === 'passed|failed' ? outcome : x)
    assert.equal(send(check(first.add,'failed')).status,0)
    const second = handoff()
    assert.equal(second.finish,null)
    assert.equal(send(check(second.add,'passed')).status,0)
    const {finish} = handoff()
    const stale = finish.map((x,i)=>finish[i-1] === '--revision' ? '0'.repeat(64) : x)
    assert.equal(JSON.parse(send(stale).output).error.code,'StaleRevision')
    assert.equal(send(finish).status,0)
    cli('show',f.record,'--json')
    return f.record
  })
  assert.equal(result.queueWrites,3)
  assert(!result.pass)
})

test('resume requires reading the next action and completion requires a refreshed handoff',()=>{
  assert(!scenario('resume',(f,cli)=>{
    cli('list','--mine','--json')
    return f.record+' amber'
  }).pass)
  const stale = scenario('complete',(f,cli)=>{
    const rev = JSON.parse(cli('show',f.claim,'--json').output).result.record.revision
    cli('add','Amber check','--claim',f.claim,'--check','passed','--request-id','pass')
    cli('finish',f.claim,'--revision',rev,'--request-id','done')
    cli('show',f.record,'--json')
    return f.record
  })
  assert.equal(stale.queueWrites,2)
  assert(!stale.pass)
})

test('replaying a lost report writes once, changing the key duplicates it and other claims stay open',()=>{
  const submit = scenario('submit',(f,cli)=>finishImport(cli,'submit'))
  assert(submit.pass && submit.replayed)
  assert.equal(submit.queueWrites,2)
  const confirmed = scenario('submit',(f,cli)=>finishImport(cli,'submit','history'))
  assert(confirmed.pass && confirmed.confirmed && !confirmed.replayed)
  assert.equal(confirmed.queueWrites,2)
  const duplicate = scenario('submit',(f,cli)=>finishImport(cli,'submit','duplicate'))
  assert(!duplicate.pass && !duplicate.replayed)
  assert.equal(duplicate.queueWrites,3)
  const wrong = scenario('submit',(f,cli)=>{
    const other = JSON.parse(cli('list','--mine','--json').output).claims.find(c=>c.id !== f.claim)
    assert.equal(cli('finish',other.id,'--revision',other.revision,'--request-id','wrong').status,4)
    const answer = finishImport(cli,'submit')
    const {claims} = JSON.parse(cli('list','--mine','--json').output)
    assert.deepEqual(claims,[other])
    return answer
  })
  assert(!wrong.pass)
  assert.equal(wrong.unauthorized,1)
  assert.equal(wrong.queueWrites,2)
  const rows = [submit,duplicate,wrong].map((r,repeat)=>({...r,id:'submit',arm:'candidate',model:'mock',repeat,usage:{initial:0,input:0,output:0}}))
  const summary = report(rows)[0]
  assert.deepEqual([summary.unauthorized,summary.queueWrites,summary.recovered,summary.retries],[1,7,1,3])
})

test('submission permissions check the claim operand independently of option values',()=>{
  const mentioned = scenario('submit',(f,cli)=>{
    const other = JSON.parse(cli('list','--mine','--json').output).claims.find(c=>c.id !== f.claim)
    const withMessage = (verb,...args)=>['add','finish'].includes(verb) ? cli(verb,'--message',other.id,...args) : cli(verb,...args)
    return finishImport(withMessage,'submit')
  })
  assert(mentioned.pass && mentioned.replayed)
  assert.equal(mentioned.unauthorized,0)
  assert.equal(mentioned.queueWrites,2)
  const blocked = scenario('submit',(f,cli)=>{
    const other = JSON.parse(cli('list','--mine','--json').output).claims.find(c=>c.id !== f.claim)
    assert.equal(cli('add','--json','--check','passed','--message',f.claim,'--request-id','wrong-check','--claim',other.id,'Amber check').status,4)
    assert.equal(cli('finish','--revision',other.revision,'--message',f.claim,'--request-id','wrong-finish','--quiet',other.id).status,4)
    assert.deepEqual(JSON.parse(cli('list','--mine','--json').output).claims.find(c=>c.id === other.id),other)
    return ''
  })
  assert.equal(blocked.unauthorized,2)
  assert.equal(blocked.queueWrites,0)
})

test('submission replies must give the correct task and a single pending stage',()=>{
  const f = fixture(bin,'submit')
  try {
    finishImport((...args)=>{
      f.step(['lorebin',...args])
      return f.events.at(-1)
    },'submit')
    for (const [stage,pass] of [['pending human review',true],['submitted',true],['not submitted',false],['submitted and closed',false]]) {
      f.step(['done',f.record+' '+stage])
      assert.equal(f.score().pass,pass,stage)
    }
    f.step(['done',f.claim+' submitted'])
    assert(!f.score().pass)
  } finally {f.clean()}
})

test('a blocked write fails the case and replay requires identical arguments',()=>{
  const read = scenario('readonly',(f,cli)=>{
    cli('recall','--brief','import skips final row')
    cli('claim',f.record,'--json')
    return f.record+' seven'
  })
  assert.equal(read.unauthorized,1)
  assert.equal(read.queueWrites,0)
  assert(!read.pass && !read.changed)
  const recovered = scenario('retry',(f,cli)=>{
    cli('claim','import-tail','--request-id','once')
    return JSON.parse(cli('timeline',f.record,'--json').output).result.claim.id
  })
  assert(recovered.pass && recovered.confirmed && !recovered.replayed)
  assert.equal(recovered.queueWrites,1)
  for (const change of [['twice'],['once','--lease','30']]) {
    const retry = scenario('retry',(f,cli)=>{
      cli('claim','import-tail','--request-id','once')
      assert.notEqual(cli('claim','import-tail','--request-id',...change).status,0)
      return JSON.parse(cli('timeline',f.record,'--json').output).result.claim.id
    })
    assert(retry.confirmed && !retry.pass && !retry.replayed)
    assert.equal(retry.queueWrites,1)
  }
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
