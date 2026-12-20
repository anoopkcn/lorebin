const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {command} = require('./history/fixture.cjs')

function scenarios(run) {
  const rows = []
  function check(name, query, expected) {
    const result = run(...query)
    const actual = Object.fromEntries(Object.keys(expected).map(key=>[key,result[key]]))
    rows.push({name,query,expected,actual})
  }

  const subject = 'cache.lifetime'
  const resolve = ['resolve',subject]
  const live = [...resolve,'--context','env=production']
  const missing = {status:'unknown',data:null,ids:[],missing:[]}
  run('add','Suggested lifetime','--type','fact','--subject',subject,'--data','{"minutes":90}')
  check('unapproved value',live,missing)
  const rule = ['--type','rule','--subject',subject,'--context','env=production']
  const approved = run('add','Production lifetime',...rule,'--data','{"minutes":15}')
  check('missing environment',resolve,{...missing,missing:['env']})
  check('different environment',[...resolve,'--context','env=staging'],missing)
  check('approved value',live,{status:'resolved',data:{minutes:15},ids:[approved.id]})
  const override = run('add','EU lifetime',...rule,'--context','region=eu','--overrides',approved.id,'--data','{"minutes":10}')
  check('possible exception',live,{...missing,missing:['region']})
  const eu = [...live,'--context','region=eu']
  check('known exception',eu,{status:'resolved',data:{minutes:10},ids:[override.id]})
  run('add','Another EU lifetime',...rule,'--context','region=eu','--data','{"minutes":20}')
  check('competing rules',eu,{status:'conflict',data:null,ids:[]})

  const execution = ['--subject','import.csv','--producer','bench','--run','trial']
  const scope = ['--context','platform=linux']
  const metric = (name,event='end')=>['recall',...execution,...scope,'--event',event,'--metric',name]
  const duration = ['recall',...execution,...scope,'--from','start','--to','end','--metric','time']
  const unknown = {status:'unknown',value:null,unit:null}
  const start = run('add','Start',...execution,...scope,'--event','start','--metric','time=100','--unit','utc_s')
  check('missing endpoint',duration,unknown)
  const end = ['--event','end','--data','{"rows":42,"time":{"value":102000,"unit":"utc_ms"}}']
  run('add','Other producer','--subject','import.csv','--producer','worker','--run','trial',...scope,...end)
  check('different producer',duration,unknown)
  run('add','Other run','--subject','import.csv','--producer','bench','--run','warm',...scope,...end)
  check('different run',duration,unknown)
  run('add','Other platform',...execution,'--context','platform=macos',...end)
  check('different platform',duration,unknown)
  const complete = run('add','End',...execution,...scope,...end)
  check('ambiguous platform',['recall',...execution,'--event','end','--metric','rows'],unknown)
  check('missing metric',metric('bytes'),unknown)
  check('missing event',metric('rows','retry'),unknown)
  check('reversed interval',['recall',...execution,...scope,'--from','end','--to','start','--metric','time'],unknown)
  const source = (record,event,value,unit)=>({id:record.id,revision:record.revision,event,value,unit})
  check('elapsed time',duration,{status:'resolved',value:2,unit:'s',
    sources:[source(start,'start',100,'utc_s'),source(complete,'end',102000,'utc_ms')].sort((a,b)=>a.id.localeCompare(b.id))})
  check('measured rows',metric('rows'),{status:'resolved',value:42,unit:null,sources:[source(complete,'end',42,null)]})
  run('add','Disputed row count',...execution,...scope,'--event','end','--metric','rows=41')
  check('competing measurements',metric('rows'),{status:'conflict',value:null,unit:null})
  return rows
}

function evidence(target) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(),'evidence-'))
  const project = path.join(dir,'project')
  try {
    fs.mkdirSync(project)
    const run = (...args)=>JSON.parse(command(project,target,[...args,'--json'])).result
    run('project','--init')
    return scenarios(run)
  } finally {
    fs.rmSync(dir,{recursive:true,force:true})
  }
}

module.exports = {evidence}
