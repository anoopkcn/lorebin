const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {suite, hash} = require('../../benchmark/suite.cjs')
const {run, verify, load} = require('../../benchmark/run.cjs')
const {report, supportCounts} = require('../../benchmark/report.cjs')

const data = suite()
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
const read = file => fs.readFileSync(file, 'utf8')
const fileFor = (dir, key) => path.join(dir, key + '.json')
const format = ({manifest,rows}) => '{\n  "manifest": ' + JSON.stringify(manifest) +
  ',\n  "rows": [\n    ' + rows.map(row => JSON.stringify(row)).join(',\n    ') + '\n  ]\n}\n'

function collect(target, dir) {
  if (dir) fs.mkdirSync(dir)
  else dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'benchmark-'))
  console.log('Benchmark runs saved in', dir)
  const git = (...args) => execFileSync('git', args, {cwd:root, encoding:'utf8'}).trim()
  const changed = git('status', '--porcelain', '--', 'src', 'build.zig', 'build.zig.zon', 'skills')
  const revision = changed ? 'local' : git('rev-parse', 'HEAD')
  for (const [key,mode,label] of jobs) {
    const system = label === 'Lorebin'
    const result = run(data, mode, system ? adapter : key, {label, target:system ? target : undefined})
    if (system) result.manifest.revision = revision
    fs.writeFileSync(fileFor(dir,key), format(result), {flag:'wx'})
    const {totals} = verify(result, data)
    console.log(label, mode, JSON.stringify(totals))
    if (totals.valid[0] !== totals.valid[1]) process.exitCode = 1
  }
  const ranks = jobs.slice(0,3).map(([key]) => load(fileFor(dir,key)))
  console.log(report(data, ranks, 'markdown').output)
}

function render(dir, check) {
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
    return {result, totals, grades, key}
  })
  const ranks = runs.slice(0,3)
  const {revision, created, target:binary} = runs[2].result.manifest
  assert(/^[a-f0-9]{64}$/.test(binary))
  assert(/^[a-f0-9]{40}$/.test(revision), 'Collect from a clean build for the docs')
  for (const key of ['target','revision','adapter','runner']) {
    assert.equal(runs[2].result.manifest[key], runs[3].result.manifest[key], 'Different builds or drivers')
  }
  const csv = report(data, ranks.map(r => r.result), 'csv').output + '\n'
  const date = new Date(created).toISOString().slice(0,10)
  const url = 'https://github.com/anoopkcn/lorebin'
  const ratio = pair => pair.join('/')
  const {single, multiple} = supportCounts(data, ranks[2].grades)
  const questions = data.states.length
  const known = data.cases.filter(c => Number.isInteger(c.result)).length
  const conflicts = data.cases.filter(c => c.result === 'conflict').length
  const unknown = data.cases.length - known - conflicts
  assert(data.cases.every(c => c.events.length === 5))
  const rows = ranks.map(({result,totals,key}) =>
    '    <tr><th scope="row"><a href="benchmark/' + key + '.json">' + result.manifest.label +
    '</a></th><td>' + ratio(totals.first) + '</td><td>' + ratio(totals.complete) + '</td><td>' + ratio(totals.empty) + '</td></tr>')
  const section = [
    '<h2 id="benchmark">Benchmark</h2>',
    '<p>Can a fresh session find all the notes it needs in one search? For example, one note names the export run that passed a load test. A second note says how many workers it used. Finding the worker count takes both notes.</p>',
    '<p>We tested ' + questions + ' questions with four versions of each history. Each search could return up to three of five notes within 2,400 bytes. In ' + known + ' histories the notes support a number. In ' + conflicts + ' more, two rules conflict and the search needs to find both. The remaining ' + unknown + ' lack enough evidence to answer.</p>',
    '<table class="comparison">',
    '  <thead><tr><th scope="col">Search</th><th scope="col">Useful first result</th><th scope="col">All evidence in three</th><th scope="col">Empty on gaps</th></tr></thead>',
    '  <tbody>', ...rows, '  </tbody>',
    '</table>',
    '<p>Lorebin found all the evidence in ' + ratio(single) + ' cases that needed one note and ' + ratio(multiple) + ' that needed several. We used these public questions to improve recall. The scores show how well it handles these particular histories.</p>',
    '<p>Word overlap counts distinct words shared with the question and breaks ties by recency. Lorebin stored the same notes as findings with identical titles. The last column counts searches that returned nothing when the history lacked an answer. A related note alone can still leave a question unanswered.</p>',
    '<p>In a separate test, Lorebin passed <a href="benchmark/state.json">' + ratio(runs[3].totals.persisted) + ' persistence sequences</a>. We checked the full set of notes after saving them, repeating a write, correcting it and deleting it. Each check ran in a new process.</p>',
    '<p>We ran this on ' + date + ' with <a href="' + url + '/commit/' + revision + '">Lorebin ' + revision.slice(0,7) + '</a>. The rows link to the raw runs. See the <a href="benchmark/trials.csv">individual scores</a>, <a href="' + url + '/tree/HEAD/benchmark">benchmark protocol</a> and <a href="' + url + '/tree/HEAD/tests/benchmark">reproduction steps</a>.</p>'
  ].map(line => '      ' + line).join('\n')
  const file = path.join(docs,'index.html')
  const html = read(file)
  const start = html.indexOf('      <h2 id="benchmark">')
  const end = html.indexOf('      <h3 id="recall-study">')
  assert(start > 0 && end > start, 'Missing benchmark headings')
  function emit(file, text) {
    if (check) assert(read(file) === text, 'Stale report: ' + file)
    else fs.writeFileSync(file, text)
  }
  if (!check) fs.mkdirSync(archive, {recursive:true})
  for (const {result,key} of runs) emit(fileFor(archive,key), format(result))
  emit(path.join(archive,'trials.csv'), csv)
  emit(file, html.slice(0,start) + section + '\n\n' + html.slice(end))
  console.log(check ? 'Benchmark report matches the archived runs.' : 'Updated the local benchmark report.')
}

const [action, ...args] = process.argv.slice(2)
if (action === 'run' && (args.length === 1 || args.length === 2)) collect(...args)
else if (action === 'docs' && args.length === 1) render(args[0], false)
else if (action === 'check' && !args.length) render(archive, true)
else throw Error('Use run BINARY [NEW_DIR], docs DIR or check')
