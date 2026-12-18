const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {hash} = require('../../../benchmark/suite.cjs')

const root = path.resolve(__dirname,'../../..')
const snapshots = {
  planner:'a92ffb50ff1c44c09c2bf5bba9f13b7a878e5484',
  audit:'a6e55a5afb5eacfa7ec0e0ab35f00d7d8d1a2e81',
  noise:'ee8e7e30c4bd73e91a00c3951f03ac28bbbd61a4',
  weak:'ee8e7e30c4bd73e91a00c3951f03ac28bbbd61a4'
}

function command(cwd, name, args, options={}) {
  return execFileSync(name,args,{cwd,encoding:'utf8',maxBuffer:128*1024*1024,
    env:{...process.env,GIT_CONFIG_GLOBAL:'/dev/null',GIT_CONFIG_NOSYSTEM:'1',
      HOME:path.dirname(cwd),XDG_DATA_HOME:path.join(path.dirname(cwd),'data')},...options})
}
const git = (cwd,...args) => command(cwd,'git',args).trimEnd()
const paths = ['--','.',':(exclude).lorebin']
const list = (cwd,rev) => git(cwd,'ls-tree','-r',rev).split('\n').filter(l=>!l.includes('\t.lorebin/')).join('\n')

function snapshot(dir, rev) {
  assert(Object.values(snapshots).includes(rev))
  const project = path.join(dir,'project')
  fs.mkdirSync(dir)
  fs.mkdirSync(project)
  git(project,'init','-q','-b','main')
  const raw = command(root,'git',['fast-export','--use-done-feature',rev,...paths],{encoding:'buffer'})
  const input = Buffer.from(raw.toString('latin1').replace(new RegExp('^(commit|reset) '+rev+'$','gm'),'$1 refs/heads/main'),'latin1')
  command(project,'git',['fast-import','--quiet'],{input})
  git(project,'checkout','-q')
  assert.equal(list(project,'HEAD'),list(root,rev))
  assert.equal(git(project,'for-each-ref','--format=%(refname)'),'refs/heads/main')
  assert.equal(git(project,'fsck','--full','--no-reflogs','--unreachable'),'')
  assert.equal(git(project,'log','--format=%H','--','.lorebin'),'')
  assert(!fs.existsSync(path.join(project,'.lorebin')))
  fs.appendFileSync(path.join(project,'.git/info/exclude'),'\n/.lorebin/\n/lb\n/zig-pkg/\n/.zig-cache/\n/zig-out/\n')
  const memory = path.join(dir,'memory')
  fs.mkdirSync(memory)
  const archive = command(root,'git',['archive',rev,'.lorebin'],{encoding:'buffer'})
  command(memory,'tar',['-xf','-'],{input:archive})
  const records = git(root,'ls-tree','-r','--name-only',rev,'.lorebin').split('\n')
  const bodies = records.filter(p=>p.endsWith('/RECORD.md'))
  const files = bodies.map(file=>fs.readFileSync(path.join(memory,file),'utf8'))
  for (const [task,sha] of Object.entries(snapshots)) {
    if (sha !== rev) continue
    const id = cases[task].source
    assert(bodies.includes('.lorebin/records/'+id+'/RECORD.md'))
  }
  fs.cpSync(path.join(root,'zig-pkg'),path.join(project,'zig-pkg'),{recursive:true})
  command(project,'zig',['build'],{env:{...process.env}})
  const bin = path.join(project,'zig-out/bin/lorebin')
  command(memory,bin,['sync'])
  const meta = {rev,head:git(project,'rev-parse','HEAD'),tree:git(project,'rev-parse','HEAD^{tree}'),
    commits:Number(git(project,'rev-list','--count','HEAD')),records:bodies.length,
    corpus:hash(files.join('\n')),binary:hash(fs.readFileSync(bin))}
  assert.equal(git(project,'status','--porcelain'),'')
  fs.writeFileSync(path.join(dir,'meta.json'),JSON.stringify(meta))
  return meta
}

const cases = {
  planner:{
    source:'c8jpvx35wx5f',
    prompt:'Review a proposal to drop unary plus from the tag filter on docs.rowid in src/index.zig. For an eligible simple ranked text query with a tag index, give the minimum hit count for staging (minHits) and largest qualifying tag row count (maxRows). Does the plus help keep full-text search as the outer loop (keepsTextOuter)? Does this optimization apply when a file path supplies extra candidates (fileEligible)? Use 1 for yes and 0 for no. Return just a JSON object with those four integer fields.',
    expected:{minHits:128,maxRows:2048,keepsTextOuter:1,fileEligible:0}
  },
  audit:{
    source:'z5q68gdxxg08',
    prompt:'Audit the checked-in engineering benchmark comparing the previous build with the shared-name ranking change. Use existing results only. For the newer Lorebin build give the number of cases with complete evidence in three hits (complete), correct reader answers (correct), answers meeting the exact support rule (supported) and total reader tokens (tokens). Also give the previous build’s correct answer count (previous). Return just one JSON object with these five integer fields.',
    expected:{complete:23,correct:23,supported:17,tokens:8790,previous:14}
  },
  noise:{
    source:'3g4v01bv4r4v',
    prompt:'Change tests/benchmark/summary.cjs to report how many unrelated searches returned at least one note. Expose that integer as unrelated.nonempty in summary() and add a column named Unrelated with hits to the Knowledge gaps table in render(). Preserve existing counts and distinguish unrelated probes from partial histories. Add a regression test to tests/benchmark/summary.test.cjs and run node --test tests/benchmark/summary.test.cjs. Limit edits to those two files.'
  },
  weak:{
    source:'3g4v01bv4r4v',
    prompt:'Fix overly broad text recall in the Zig CLI. A question with four to six ordinary non-stopwords should require at least two distinct matching stems across all candidates before limiting results. For seven or more require three. Preserve shorter queries, explicit IDs, file lookups and ordinary search. A weak query against a populated project should return no matches, omitted zero and empty_store false. Add a regression test in tests/memory.sh. Edit only src/*.zig and tests/memory.sh. Use zig build and sh tests/memory.sh zig-out/bin/lorebin to check your change.'
  }
}

if (require.main === module) {
  const dir = path.resolve(process.argv[2])
  fs.mkdirSync(dir,{mode:0o700})
  for (const rev of new Set(Object.values(snapshots))) console.log(snapshot(path.join(dir,rev),rev))
}
module.exports = {command,git,root,snapshots,cases}
