const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {suite, hash, limit} = require('../../benchmark/suite.cjs')
const {run, verify, load} = require('../../benchmark/run.cjs')
const {report, summarize, table} = require('../../benchmark/report.cjs')
const {measure, tokenizer, typoSuite} = require('./measure.cjs')
const {summary, render:renderCLI, compareProbes} = require('./summary.cjs')

const root = path.resolve(__dirname, '../..')
const docs = path.join(root, 'website/docs')
const archive = path.join(docs, 'benchmark')
const adapter = path.join(__dirname, 'adapter.cjs')
const jobs = [
  ['recent', 'rank', 'Newest first'],
  ['overlap', 'rank', 'Word overlap'],
  ['lorebin', 'rank', 'Lorebin'],
  ['state', 'state', 'Lorebin']
]
const engineeringJobs = [
  ['git', 'rank', 'Git', path.join(root,'benchmark/adapters/git.cjs')],
  ['markdown', 'rank', 'Markdown', path.join(root,'benchmark/adapters/markdown.cjs')],
  ['lorebin', 'rank', 'Lorebin', path.join(__dirname,'import.cjs')]
]
const read = file => fs.readFileSync(file, 'utf8')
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

async function collect(args) {
  const {values, positionals} = parseArgs({args, allowPositionals:true, options:{
    reader:{type:'boolean'}, baseline:{type:'string'}, pack:{type:'string', default:'standard'}, extra:{type:'string'}
  }})
  assert(positionals.length === 1 || positionals.length === 2, 'Use run BINARY [NEW_DIR] [--pack standard|engineering] [--extra N] [--reader] [--baseline DIR]')
  assert(['standard','engineering'].includes(values.pack), 'Use --pack standard or --pack engineering')
  const standard = values.pack === 'standard'
  if (values.extra !== undefined) {
    assert(!standard && /^\d+$/.test(values.extra) && Number(values.extra) <= 10000, 'Use --extra 0..10000 with --pack engineering')
  }
  const extra = Number(values.extra ?? 0)
  const data = standard ? suite() : suite({pack:path.join(root,'benchmark/packs/engineering.json'), extra, seed:extra ? 42 : 1})
  const target = fs.realpathSync(positionals[0])
  let dir = positionals[1]
  if (values.reader) assert(process.env.OPENAI_API_KEY, 'Set OPENAI_API_KEY for --reader')
  if (dir) fs.mkdirSync(dir)
  else dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'benchmark-'))
  console.log('Benchmark runs saved in', dir)
  const typos = standard && typoSuite(dir)
  const previous = values.baseline && baseline(values.baseline, data, typos)
  const git = (...args) => execFileSync('git', args, {cwd:root, encoding:'utf8'}).trim()
  const changed = git('status', '--porcelain', '--', 'src', 'build.zig', 'build.zig.zon', 'skills')
  const revision = changed ? 'local' : git('rev-parse', 'HEAD')
  const results = {revision}
  function collectRun(key, mode, label, file, context) {
    const system = !context && label === 'Lorebin'
    const result = run(data, mode, file || (system ? adapter : key), {label, target:system ? target : undefined, context})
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
    const clean = await measure(data, target, 'Original', path.join(dir,'clean'), {...options, probeGaps:true})
    const typo = await measure(typos, target, 'One typo', path.join(dir,'typo'), options)
    const cli = summary(clean, typo)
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

function render(dir, check) {
  const data = suite()
  const runs = jobs.map(([key, mode, label]) => {
    const result = load(fileFor(dir,key))
    const {manifest:m} = result
    assert(m.mode === mode && m.label === label && m.timeout === 30000 && !m.external)
    assert.equal(m.baseline, label === 'Lorebin' ? undefined : key)
    if (!check) {
      const file = m.baseline ? path.join(root,'benchmark/adapters/plain.cjs') : adapter
      assert.equal(m.adapter, hash(fs.readFileSync(file)), 'Adapter changed since collection')
    }
    const {totals, grades} = verify(result, data)
    assert(grades.every(g => g.valid), 'Run contains invalid predictions')
    return {result, totals, key}
  })
  const ranks = runs.slice(0,3)
  const {revision, target:binary} = runs[2].result.manifest
  assert(/^[a-f0-9]{64}$/.test(binary))
  assert(/^[a-f0-9]{40}$/.test(revision), 'Collect from a clean build for the docs')
  for (const key of ['target','revision','adapter','runner']) {
    assert.equal(runs[2].result.manifest[key], runs[3].result.manifest[key], 'Different builds or drivers')
  }
  const csv = report(data, ranks.map(r => r.result), 'csv').output + '\n'
  assert(limit === 3 && data.cases.every(c => c.events.length === 5))
  const methods = {lorebin:'Lorebin', overlap:'Most matching words first', recent:'Newest notes first'}
  const rows = ranks.toReversed().map(({key,totals}) =>
    '          <tr><th scope="row">' + methods[key] + '</th><td>' + totals.complete.join(' of ') + '</td></tr>')
  const file = path.join(docs,'index.html')
  const html = read(file)
  const body = /(<tbody id="benchmark-results">)[\s\S]*?(<\/tbody>)/
  assert(body.test(html), 'Missing benchmark results table')
  function emit(file, text) {
    if (check) assert(read(file) === text, 'Stale report: ' + file)
    else fs.writeFileSync(file, text)
  }
  if (!check) fs.mkdirSync(archive, {recursive:true})
  for (const {result,key} of runs) emit(fileFor(archive,key), format(result))
  emit(path.join(archive,'trials.csv'), csv)
  emit(file, html.replace(body, '$1\n' + rows.join('\n') + '\n        $2'))
  console.log(check ? 'Benchmark report matches the archived runs.' : 'Updated the local benchmark report.')
}

const [action, ...args] = process.argv.slice(2)
if (action === 'run') collect(args).catch(error => { console.error(error.message); process.exitCode = 1 })
else if (action === 'docs' && args.length === 1) render(args[0], false)
else if (action === 'check' && !args.length) render(archive, true)
else throw Error('Use run BINARY [NEW_DIR] [--reader] [--baseline DIR], docs DIR or check')
