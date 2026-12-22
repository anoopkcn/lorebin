const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {project, projectCases, engineeringCases, writeRecord, extractProject, filler, checkCases} = require('./cases.cjs')
const {limit, maxBytes, environment, lorebin, overlap, bm25, gitLog, checkResults} = require('./methods.cjs')
const {grade, lostCases, percentile} = require('./score.cjs')
const {decide, checkoutProject, reviewDiffs, diffBaselines, triggers, diffs} = require('./structured.cjs')
const {check} = require('./check.cjs')
const {trace, cases: traceCases} = require('./trace.cjs')
const {typed, weak, projects: typedProjects} = require('./typed.cjs')
const {markdown} = require('./report.cjs')

const areas = ['find', 'decide', 'notice', 'check', 'trace', 'typed', 'weak', 'cost']

const hash = data => createHash('sha256').update(data).digest('hex')

function withTemp(work) {
  const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'lorebin-benchmark-')))
  try {
    return work(dir)
  } finally {
    fs.rmSync(dir, {recursive: true, force: true})
  }
}

function ask(search, item, method, rows) {
  for (const [wording, question] of [['original', item.question], ['misspelled', item.typo]]) {
    if (!question || (wording === 'misspelled' && !item.needs.length)) continue
    const results = search(question)
    const bytes = checkResults(results)
    rows.push({area: 'find', id: item.id, set: item.set, split: item.split, wording, method,
      records: results.map(result => result.id), bytes, grade: grade(item, results)})
  }
}

function find(methods) {
  const rows = []
  withTemp(home => {
    const dir = path.join(home, 'project')
    extractProject(dir)
    for (const [name, open] of methods) {
      if (name === 'git-log') continue
      const search = open(dir, home)
      for (const item of projectCases()) ask(search, item, name, rows)
    }
  })
  for (const item of engineeringCases()) {
    withTemp(home => {
      const dir = path.join(home, 'project')
      fs.mkdirSync(path.join(dir, '.lorebin/records'), {recursive: true})
      item.notes.forEach((note, i) => writeRecord(dir, note, i))
      for (const [name, open] of methods) ask(open(dir, home), item, name, rows)
    })
  }
  return rows
}

function perBuild(binaries, work) {
  return binaries.flatMap(([name, binary]) => withTemp(home => work(binary, home)).map(row => ({...row, method: name})))
}

function notice(binaries) {
  const rows = perBuild(binaries, (binary, home) => triggers(binary, path.join(home, 'project'), path.join(home, 'home')))
  withTemp(home => {
    const dir = path.join(home, 'project')
    checkoutProject(dir)
    for (const [name, binary] of binaries) rows.push(...reviewDiffs(name, binary, dir, path.join(home, name)))
    rows.push(...diffBaselines(dir))
  })
  return rows
}

function cost(binaries, sizes) {
  return withTemp(home => {
    const dir = path.join(home, 'project')
    extractProject(dir)
    const questions = projectCases().filter(item => item.set === 'project')
    let count = fs.readdirSync(path.join(dir, '.lorebin/records')).length
    const start = count
    const out = []
    for (const target of [count, ...sizes]) {
      for (; count < target; count++) writeRecord(dir, filler(count - start + 1), count)
      for (const [name, binary] of binaries) {
        const own = path.join(home, name)
        fs.mkdirSync(own, {recursive: true})
        const options = {cwd: dir, env: environment(own), encoding: 'utf8', maxBuffer: 1 << 26, stdio: ['ignore', 'pipe', 'pipe']}
        const call = (...args) => {
          const begin = performance.now()
          const stdout = execFileSync(binary, ['--root', dir, ...args], options)
          return {stdout, ms: performance.now() - begin}
        }
        fs.rmSync(path.join(dir, '.lorebin/cache'), {recursive: true, force: true})
        const index = call('sync').ms
        const read = item => call('recall', '--local', '--limit', String(limit), '--max-bytes', String(maxBytes), '--', item.question)
        read(questions[0])
        const calls = [1, 2, 3].flatMap(() => questions.map(read))
        const search = lorebin(binary)(dir, own)
        const complete = questions.filter(item => grade(item, search(item.question)).complete).length
        const times = calls.map(entry => entry.ms)
        out.push({records: count, method: name, indexMs: index, medianMs: percentile(times, 0.5), p95Ms: percentile(times, 0.95),
          printedBytes: calls.reduce((n, entry) => n + Buffer.byteLength(entry.stdout), 0) / calls.length,
          complete, questions: questions.length})
      }
    }
    return out
  })
}

function version(binary) {
  return execFileSync(binary, ['--version'], {encoding: 'utf8'}).trim()
}

function main() {
  const {values} = parseArgs({options: {
    lorebin: {type: 'string', default: path.resolve(__dirname, '../../zig-out/bin/lorebin')},
    baseline: {type: 'string'}, only: {type: 'string', default: areas.join(',')}, out: {type: 'string'}, sizes: {type: 'string', default: '1000,10000'}
  }})
  const sizes = values.sizes.split(',').map(Number)
  assert(sizes.every((n, i) => Number.isSafeInteger(n) && n > (sizes[i - 1] ?? 200)), 'Use increasing sizes above 200')
  const chosen = values.only.split(',')
  assert(chosen.every(area => areas.includes(area)), 'Choose from ' + areas.join(', '))
  const binaries = [['lorebin', fs.realpathSync(values.lorebin)]]
  if (values.baseline) binaries.push(['previous', fs.realpathSync(values.baseline)])
  const cases = [...projectCases(), ...engineeringCases()]
  checkCases(cases)
  const out = values.out ? path.resolve(values.out) : fs.mkdtempSync(path.join(os.tmpdir(), 'lorebin-offline-'))
  fs.mkdirSync(out, {recursive: true})
  const methods = [...binaries.map(([name, binary]) => [name, lorebin(binary)]), ['bm25', bm25], ['overlap', overlap], ['git-log', gitLog]]
  const work = {
    find: () => find(methods),
    decide: () => perBuild(binaries, (binary, home) => decide(binary, path.join(home, 'project'), path.join(home, 'home'))),
    notice: () => notice(binaries),
    check: () => perBuild(binaries, check),
    trace: () => trace(binaries, withTemp),
    typed: () => typed(binaries, withTemp),
    weak: () => weak(binaries, withTemp)
  }
  const rows = Object.keys(work).filter(area => chosen.includes(area)).flatMap(area => work[area]())
  const of = name => rows.filter(row => row.method === name)
  const run = {
    created: new Date().toISOString(), limit, maxBytes, records: project.revision, cases: hash(JSON.stringify([cases, diffs, traceCases, typedProjects])),
    machine: {cpu: os.cpus()[0].model, platform: process.platform + '-' + process.arch, node: process.version},
    binaries: Object.fromEntries(binaries.map(([name, file]) => [name, {version: version(file), sha256: hash(fs.readFileSync(file))}])),
    lost: values.baseline ? lostCases(of('previous'), of('lorebin')) : undefined,
    cost: chosen.includes('cost') ? cost(binaries, sizes) : [], rows
  }
  fs.writeFileSync(path.join(out, 'results.json'), JSON.stringify(run, null, 1) + '\n')
  const report = markdown(run)
  fs.writeFileSync(path.join(out, 'report.md'), report)
  process.stdout.write(report + '\nSaved in ' + out + '\n')
  if (run.lost?.length) process.exitCode = 1
}

if (require.main === module) main()
module.exports = {withTemp}
