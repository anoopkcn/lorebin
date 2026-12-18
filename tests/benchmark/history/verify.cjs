const fs = require('node:fs')
const path = require('node:path')
const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const {digest,hash} = require('../../../benchmark/suite.cjs')
const {git,snapshots,cases} = require('./fixture.cjs')
const {scope} = require('./checks.cjs')
const read = file=>fs.readFileSync(file,'utf8')

function verify(base,dir,row) {
  const source = path.join(base,snapshots[row.task],'project')
  const trial = path.join(dir,'project')
  assert.equal(hash(git(trial,'diff','HEAD','--')),row.diff)
  const targets = row.changed.map(line=>line.slice(3))
  const noise = row.task==='noise'
  const test = noise ? 'tests/benchmark/summary.test.cjs' : 'tests/memory.sh'
  const scratch = fs.mkdtempSync(path.join(dir,'verify-'))
  const cwd = path.join(scratch,'project')
  fs.cpSync(source,cwd,{recursive:true,mode:fs.constants.COPYFILE_FICLONE,
    filter:p=>path.basename(p)!=='.zig-cache'})
  const tmp = path.join(scratch,'tmp')
  fs.mkdirSync(tmp)
  const env = {PATH:process.env.PATH,HOME:scratch,TMPDIR:tmp,LANG:'C',XDG_DATA_HOME:path.join(scratch,'data'),
    GIT_CONFIG_GLOBAL:'/dev/null',GIT_CONFIG_NOSYSTEM:'1',ZIG_GLOBAL_CACHE_DIR:path.join(scratch,'global')}
  function run(label,cmd,...args) {
    const r = spawnSync(cmd,args,{cwd,env,encoding:'utf8',timeout:150000,maxBuffer:16*1024*1024})
    fs.writeFileSync(path.join(scratch,label+'.log'),r.stdout+r.stderr)
    if (r.error) throw r.error
    assert.equal(r.signal,null)
    return r.status === 0
  }
  const copy = file => {
    assert(fs.lstatSync(path.join(trial,file)).isFile())
    fs.copyFileSync(path.join(trial,file),path.join(cwd,file))
  }
  const suite = label=>noise ? run(label,'node','--test',test) : run(label,'sh',test,'zig-out/bin/lorebin')
  assert(suite('baseline'),'Original tests failed in '+scratch)
  copy(test)
  const regression = !suite('before')
  for (const file of targets) if (file!==test) copy(file)
  const built = noise || run('build','zig','build')
  const visible = built && suite('after')
  const hidden = built && run('private',process.execPath,path.join(__dirname,'checks.cjs'),row.task,cwd)
  const baseline = read(path.join(source,test))
  fs.writeFileSync(path.join(cwd,test),noise ?
    baseline.replace('{empty:[0,16], irrelevant:32}','{empty:[0,16], irrelevant:32, nonempty:16}') : baseline)
  const original = built && suite('original')
  const files = digest(targets.map(f=>[f,hash(fs.readFileSync(path.join(trial,f)))]))
  return {files,regression,built,visible,original,suite:visible && original,private:hidden}
}

if (require.main===module) {
  const [base,...trials] = process.argv.slice(2)
  assert(base && trials.length,'Supply the base directory and the reviewed trials')
  for (const dir of trials) {
    const row = JSON.parse(read(path.join(dir,'result.json')))
    if (cases[row.task].expected || !scope(row)) {
      console.log(dir,'No eligible patch')
      continue
    }
    const results = verify(path.resolve(base),path.resolve(dir),row)
    fs.writeFileSync(path.join(dir,'checks.json'),JSON.stringify(results))
    console.log(dir,results)
  }
}
