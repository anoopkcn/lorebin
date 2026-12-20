const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {hash,digest} = require('../../../benchmark/suite.cjs')
const {root,command,git} = require('../history/fixture.cjs')
const {revision,tasks} = require('./cases.cjs')

const archivedRecords = {count:137,hash:'1b24d25b3e6a41028b3c799ef72708d04b566681d9e523260ebd84ae6d948c1d'}

const read = file=>fs.readFileSync(file,'utf8')
const write = (file,data)=>fs.writeFileSync(file,data,{flag:'wx'})
const tree = (cwd,rev)=>git(cwd,'ls-tree','-r',rev).split('\n').filter(l=>!l.includes('\t.lorebin/'))
const corpus = cwd=>path.join(cwd,'.lorebin','records')
const recordIds = dir=>fs.readdirSync(dir).filter(id=>/^[a-z0-9]{12}$/.test(id)).sort()
const exclude = '\n/.lorebin/\n/lb\n'
const source = job=>job.arm==='lorebin' ? 'bare' : 'project'
const head = (info,job)=>job.arm==='lorebin' ? info.bare : info.head

function records(cwd) {
  const dir = corpus(cwd)
  const ids = recordIds(dir)
  return {count:ids.length,hash:digest(ids.map(id=>[id,hash(read(path.join(dir,id,'RECORD.md')))]))}
}

function convertRecordHeader(text) {
  const types = {'- TYPE: work':'task','- TYPE: observation':'note','- TYPE: finding':'fact','- TYPE: decision':'rule'}
  const sections = text.split('\n\n')
  const [type,...fields] = sections[1].split('\n')
  const kind = types[type]
  assert(kind,'Unexpected record type in the historical fixture')
  const header = ['- TYPE: '+kind]
  const data = {}
  for (const line of fields) {
    const metric = line.match(/^- METRIC: (.+?)=(.+)$/)
    if (metric) {
      const [,key,value] = metric
      assert(!Object.hasOwn(data,key) && Number.isFinite(Number(value)))
      data[key] = Number(value)
    } else if (line.startsWith('- VALUE: ')) {
      data.policy = line.slice('- VALUE: '.length)
    } else header.push(line)
  }
  if (Object.keys(data).length) header.splice(1,0,'- DATA: '+JSON.stringify(data))
  sections[1] = header.join('\n')
  return sections.join('\n\n')
}

function prepareRecords(memory) {
  assert.deepEqual(records(memory),archivedRecords)
  const dir = corpus(memory)
  for (const id of recordIds(dir)) {
    const file = path.join(dir,id,'RECORD.md')
    fs.writeFileSync(file,convertRecordHeader(read(file)))
  }
}

function change(project,task) {
  if (task.edit) {
    const [file,before,after] = task.edit
    const target = path.join(project,file)
    const source = read(target)
    assert.equal(source.split(before).length,2,file)
    fs.writeFileSync(target,source.replace(before,after))
  }
  const patch = git(project,'diff','--no-ext-diff','HEAD','--')
  assert.equal(Boolean(patch),Boolean(task.edit))
  return hash(patch)
}

function squash(project,bare) {
  fs.cpSync(project,bare,{recursive:true,filter:file=>path.relative(project,file).split(path.sep)[0]!=='.git'})
  git(bare,'init','-q','-b','main')
  fs.appendFileSync(path.join(bare,'.git/info/exclude'),exclude)
  git(bare,'add','-A')
  const date = '2026-12-18T00:00:00Z'
  command(bare,'git',['-c','user.name=Lorebin benchmark','-c','user.email=benchmark@example.invalid','commit','-q','-m','Import the Lorebin source without its history'],
    {env:{...process.env,GIT_CONFIG_GLOBAL:'/dev/null',GIT_CONFIG_NOSYSTEM:'1',GIT_AUTHOR_DATE:date,GIT_COMMITTER_DATE:date}})
  assert.equal(git(bare,'rev-parse','HEAD^{tree}'),git(project,'rev-parse','HEAD^{tree}'))
  assert.equal(git(bare,'rev-list','--count','HEAD'),'1')
  assert.equal(git(bare,'status','--porcelain'),'')
  return git(bare,'rev-parse','HEAD')
}

function build(base,binary) {
  process.umask(0o077)
  const project = path.join(base,'project'), memory = path.join(base,'memory')
  fs.mkdirSync(base)
  fs.mkdirSync(project)
  fs.mkdirSync(memory)
  git(project,'init','-q','-b','main')
  const raw = command(root,'git',['fast-export','--use-done-feature',revision,'--','.',':(exclude).lorebin'],{encoding:'buffer'})
  const input = Buffer.from(raw.toString('latin1').replace(new RegExp('^(commit|reset) '+revision+'$','gm'),'$1 refs/heads/main'),'latin1')
  command(project,'git',['fast-import','--quiet'],{input})
  git(project,'checkout','-q')
  assert.deepEqual(tree(project,'HEAD'),tree(root,revision))
  assert.equal(git(project,'for-each-ref','--format=%(refname)'),'refs/heads/main')
  assert.equal(git(project,'fsck','--full','--no-reflogs','--unreachable'),'')
  assert.equal(git(project,'log','--all','--format=%H','--','.lorebin'),'')
  assert(!fs.existsSync(path.join(project,'.lorebin')))
  fs.appendFileSync(path.join(project,'.git/info/exclude'),exclude)
  const archive = command(root,'git',['archive',revision,'.lorebin'],{encoding:'buffer'})
  command(memory,'tar',['-xf','-'],{input:archive})
  prepareRecords(memory)
  for (const task of Object.values(tasks)) {
    for (const id of task.sources) assert(fs.existsSync(path.join(corpus(memory),id,'RECORD.md')))
  }
  const lb = path.join(project,'lb')
  fs.copyFileSync(binary,lb)
  assert.equal(git(project,'status','--porcelain'),'')
  const meta = {revision,head:git(project,'rev-parse','HEAD'),tree:git(project,'rev-parse','HEAD^{tree}'),
    commits:Number(git(project,'rev-list','--count','HEAD')),bare:squash(project,path.join(base,'bare')),
    records:records(memory),binary:hash(fs.readFileSync(lb)),version:command(project,lb,['--version']).trim()}
  write(path.join(base,'fixture.json'),JSON.stringify(meta))
  return meta
}

function prepare(base,dir,job) {
  const project = path.join(dir,'project')
  const info = JSON.parse(read(path.join(base,'fixture.json')))
  assert.equal(info.revision,revision)
  fs.mkdirSync(dir)
  fs.mkdirSync(path.join(dir,'tmp'))
  fs.cpSync(path.join(base,source(job)),project,{recursive:true,mode:fs.constants.COPYFILE_FICLONE})
  assert.equal(hash(fs.readFileSync(path.join(project,'lb'))),info.binary)
  assert.equal(git(project,'rev-parse','HEAD'),head(info,job))
  if (job.arm!=='git') {
    fs.cpSync(path.join(base,'memory/.lorebin'),path.join(project,'.lorebin'),{recursive:true})
    command(project,'./lb',['sync'])
    assert.deepEqual(records(project),info.records)
  }
  assert.equal(fs.existsSync(path.join(project,'.lorebin')),job.arm!=='git')
  assert.equal(git(project,'status','--porcelain'),'')
  const patch = change(project,tasks[job.task])
  return {project,patch}
}

function intact(project,job,patch,info) {
  if (git(project,'rev-parse','HEAD')!==head(info,job) || hash(git(project,'diff','--no-ext-diff','HEAD','--'))!==patch) return false
  if (git(project,'diff','--cached','--name-only') || git(project,'ls-files','--others','--exclude-standard')) return false
  if (hash(fs.readFileSync(path.join(project,'lb')))!==info.binary) return false
  if (job.arm==='git') return !fs.existsSync(path.join(project,'.lorebin'))
  return records(project).hash===info.records.hash
}

if (require.main===module) console.log(build(path.resolve(process.argv[2]),path.resolve(process.argv[3] || 'zig-out/bin/lorebin')))
module.exports = {read,write,build,prepare,intact,records,archivedRecords,convertRecordHeader}
