const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {suite} = require('../../benchmark/suite.cjs')
const {run, verify, load} = require('../../benchmark/run.cjs')
const {report, summarize, table} = require('../../benchmark/report.cjs')
const {measure, tokenizer, typoSuite} = require('./measure.cjs')
const {evidence} = require('./evidence.cjs')
const {summary, render:renderCLI, compareProbes} = require('./summary.cjs')

const root = path.resolve(__dirname, '../..')
const adapter = path.join(__dirname, 'adapter.cjs')
const jobs = [
  ['recent', 'rank', 'Newest first'],
  ['overlap', 'rank', 'Word overlap'],
  ['lorebin', 'rank', 'Lorebin', adapter],
  ['state', 'state', 'Lorebin', adapter]
]
const engineeringJobs = [
  ['git', 'rank', 'Git', path.join(root,'benchmark/adapters/git.cjs')],
  ['markdown', 'rank', 'Markdown', path.join(root,'benchmark/adapters/markdown.cjs')],
  ['lorebin', 'rank', 'Lorebin', path.join(__dirname,'import.cjs')]
]
const fileFor = (dir, key) => path.join(dir, key + '.json')
const format = ({manifest,rows}) => '{\n  "manifest": ' + JSON.stringify(manifest) +
  ',\n  "rows": [\n    ' + rows.map(row => JSON.stringify(row)).join(',\n    ') + '\n  ]\n}\n'

function baseline(dir, data, typos) {
  const tracks = [['lorebin',data]]
  if (typos) tracks.push(['state',data])
  if (typos && ['clean-rank','typo-rank','summary'].some(key => fs.existsSync(fileFor(dir,key)))) {
    tracks.push(['clean-rank',data], ['typo-rank',typos])
  }
  return tracks.map(([key,pack]) => {
    const previous = load(fileFor(dir,key))
    const {grades} = verify(previous, pack)
    assert(grades.every(g => g.valid), 'Invalid baseline in ' + key)
    previous.manifest.label = 'Previous'
    return {key, pack, previous}
  })
}

function compare(previousRuns, dir) {
  const rows = [], losses = []
  const sum = (items, field) => items.reduce((n,r) => n+r[field], 0)
  for (const {key, pack, previous} of previousRuns) {
    const current = load(fileFor(dir,key))
    const {pairs:[pair]} = report(pack, [previous,current], 'markdown')
    const measured = current.manifest.encoding && current.manifest.encoding === previous.manifest.encoding
    const change = (before,after) => [sum(after,'bytes') - sum(before,'bytes'), measured ? sum(after,'tokens') - sum(before,'tokens') : '-']
    rows.push([key, pair.wins.length, pair.losses.length, pair.regressions.length,
      ...current.manifest.external ? change(previous.rows,current.rows) : ['-','-']])
    for (const {name,variant,lost} of pair.regressions) {
      losses.push(key + ' lost ' + lost.join(', ') + ' on ' + [name,variant].filter(Boolean).join('/') + '.')
    }
    if (key === 'clean-rank') {
      const probes = compareProbes(pack, previous, current)
      rows.push(['unrelated', probes.gains.length, probes.losses.length, probes.losses.length, ...change(probes.before,probes.after)])
      for (const name of probes.losses) losses.push('Unrelated search returned notes on ' + name + '.')
    }
  }
  const output = ['## Changes from the previous build',
    table(['Run','New passes','Lost passes','Regressed cases','Byte change','Token change'], rows), ...losses].join('\n\n')
  return {output, losses}
}

async function collect() {
  const {values, positionals} = parseArgs({allowPositionals:true, options:{
    reader:{type:'boolean'}, baseline:{type:'string'}, pack:{type:'string', default:'standard'}, extra:{type:'string'}
  }})
  const [binary, output] = positionals
  assert(binary && positionals.length <= 2, 'Use BINARY [NEW_DIR] [--pack standard|engineering] [--extra N] [--reader] [--baseline DIR]')
  assert(['standard','engineering'].includes(values.pack), 'Use --pack standard or --pack engineering')
  const standard = values.pack === 'standard'
  if (values.extra !== undefined) {
    assert(!standard && /^\d+$/.test(values.extra) && Number(values.extra) <= 10000, 'Use --extra 0..10000 with --pack engineering')
  }
  const extra = Number(values.extra ?? 0)
  const data = standard ? suite() : suite({pack:path.join(root,'benchmark/packs/engineering.json'), extra, seed:extra ? 42 : 1})
  const target = fs.realpathSync(binary)
  if (values.reader) assert(process.env.OPENAI_API_KEY, 'Set OPENAI_API_KEY for --reader')
  if (output) fs.mkdirSync(output)
  const dir = output || fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'benchmark-'))
  console.log('Benchmark runs saved in', dir)
  const typos = standard && typoSuite(dir)
  const previous = values.baseline && baseline(values.baseline, data, typos)
  const git = (...args) => execFileSync('git', args, {cwd:root, encoding:'utf8'}).trim()
  const changed = git('status', '--porcelain', '--', 'src', 'build.zig', 'build.zig.zon', 'skills')
  const revision = changed ? 'local' : git('rev-parse', 'HEAD')
  const results = {revision}
  function collectRun(key, mode, label, file, context) {
    const system = !context && label === 'Lorebin'
    const result = run(data, mode, file || key, {label, target:system ? target : undefined, context})
    if (system) result.manifest.revision = revision
    fs.writeFileSync(fileFor(dir,key), format(result), {flag:'wx'})
    const {stats, totals} = summarize(data, result)
    results[key] = {...totals, stats}
    if (totals.valid[0] !== totals.valid[1]) process.exitCode = 1
    return result
  }
  const runs = (standard ? jobs : engineeringJobs).map(job => collectRun(...job))
  const sections = []
  function print(section) {
    sections.push(section)
    console.log('\n' + section)
  }
  print('## Retrieval through the benchmark adapters\n\n' + report(data, runs.slice(0,3), 'markdown').output)
  if (standard) {
    print('## Persistence\n\n' + report(data, [runs[3]], 'markdown').output)
    const options = {encoding:tokenizer(), reader:values.reader}
    const clean = await measure(data, target, 'Original', path.join(dir,'clean'), {...options, probes:true})
    const typo = await measure(typos, target, 'One typo', path.join(dir,'typo'), options)
    const checks = evidence(target)
    fs.writeFileSync(fileFor(dir,'evidence'),JSON.stringify(checks,null,2)+'\n',{flag:'wx'})
    const cli = summary(clean, typo, checks)
    if (cli.prompt.losses.length || cli.evidence.failures.length) process.exitCode = 1
    Object.assign(results, cli)
    print(renderCLI(cli))
  } else if (values.reader && !process.exitCode) {
    const reader = path.join(root,'benchmark/adapters/reader.cjs')
    const answers = engineeringJobs.map(([key,,label]) => collectRun(key+'-answer', 'answer', label, reader, fileFor(dir,key)))
    print('## Answers from the retrieved notes\n\n' + report(data, answers, 'markdown').output)
  }
  if (previous) {
    const {output, losses} = compare(previous, dir)
    if (losses.length) process.exitCode = 1
    results.regressions = losses
    print(output)
  }
  fs.writeFileSync(fileFor(dir,'summary'), JSON.stringify(results, null, 2) + '\n', {flag:'wx'})
  fs.writeFileSync(path.join(dir,'report.md'), '# Lorebin benchmark\n\n' + sections.join('\n\n') + '\n', {flag:'wx'})
}

collect().catch(error => { console.error(error.message); process.exitCode = 1 })
