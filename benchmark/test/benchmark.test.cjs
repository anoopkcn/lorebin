const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {spawnSync} = require('node:child_process')
const {suite, digest, phases, publicInput} = require('../suite.cjs')
const {score, snapshot} = require('../grade.cjs')
const {manifest, verify, readerPackets, load} = require('../run.cjs')
const {report} = require('../report.cjs')

const data = suite()
const rank = items => items.map(({id, sets}) => ({id, hits: sets.at(-1)}))
const answers = items => items.map(({id, result, sets}) => ({id, result, sources: sets.at(-1)}))
const external = (label, rows, mode = 'rank') => ({manifest: manifest(data, mode, label, {external: true, predictions: digest(rows)}), rows})

function temp(t) {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'bench-tests-'))
  t.after(() => fs.rmSync(cwd, {force: true, recursive: true}))
  return cwd
}

function cli(cwd, args, status = 0, input) {
  const result = spawnSync(process.execPath, [path.join(__dirname, '..'), ...args], {cwd, input, encoding: 'utf8'})
  assert.equal(result.status, status, result.stderr)
  return result
}

test('each variant changes one event and exports no key', () => {
  assert.equal(data.cases.length, 64)
  assert.equal(data.states.length, 16)
  const engineering = path.join(__dirname, '../packs/engineering.json')
  assert.equal(suite({pack:engineering}).states.length, 12)
  const evidence = item => item.sets.map(ids => ids.map(n => item.events[n - 1].text))
  for (const pack of ['standard',engineering]) {
    const {cases} = suite({pack})
    const expanded = suite({pack, extra:17, seed:8})
    assert.deepEqual(expanded, suite({pack, extra:17, seed:8}))
    assert.notEqual(expanded.spec.inputs, suite({pack, extra:17, seed:9}).spec.inputs)
    for (const c of cases) {
      const base = cases.find(b => b.variant === 'base' && b.name === c.name)
      assert.equal(c.events.filter((e,i) => e.text !== base.events[i].text).length, c === base ? 0 : 1)
      assert.deepEqual(Object.keys(publicInput(c)), ['protocol','id','events','question'])
      const larger = expanded.cases.find(item => item.name === c.name && item.variant === c.variant)
      assert.deepEqual(evidence(c), evidence(larger))
    }
  }
})

test('custom packs reject impossible or contradictory keys', t => {
  const pack = path.join(temp(t), 'pack.json')
  const [family] = require('../packs/standard.json')
  for (const patch of [
    {change: {...family.change, result: family.base.result}},
    {gap: {...family.gap, sources: [2]}},
    {base: {...family.base, sources: [9]}},
    {base: {...family.base, sources: [1,1]}},
    {noise: {...family.noise, text: family.history[family.noise.source-1]}},
    {history: family.history.map(() => 'é'.repeat(1201))}
  ]) {
    fs.writeFileSync(pack, JSON.stringify([{...family, ...patch}]))
    assert.throws(() => suite({pack}))
  }
})

for (const name of ['git','markdown']) {
  test(name + ' searches the saved notes and respects both limits', t => {
    if (name === 'git' && spawnSync('git',['--version']).error) return t.skip('Git is unavailable')
    const cwd = temp(t)
    function ask(body) {
      const input = JSON.stringify({mode:'rank',...body})
      const result = spawnSync(process.execPath, [path.join(__dirname,'../adapters',name+'.cjs')], {cwd, input, encoding:'utf8'})
      assert.equal(result.status, 0, result.stderr)
      return JSON.parse(result.stdout)
    }
    const events = ['Build delay','Slow build','The rebuild','The delay'].map((text,i) => ({source:i+1,text}))
    assert.deepEqual(ask({op:'put',events}), {ok:true})
    const search = (limit,maxBytes) => ask({op:'rank', question:'The BUILD delay?', limit, maxBytes}).hits
    const order = name === 'git' ? [4,2,1] : [4,1,3]
    assert.deepEqual(search(3,2400), order)
    assert.deepEqual(search(1,2400), order.slice(0,1))
    assert.deepEqual(search(3,9), [4])
  })
}

test('ranking requires full support within both limits and keeps unknowns separate', () => {
  const predictions = rank(data.cases)
  const {totals} = score(data, 'rank', predictions.toReversed())
  assert.deepEqual(totals, {valid:[64,64], first:[52,52], complete:[52,52], empty:[12,12]})
  const c = data.cases.find(item => item.sets[0].length > 1)
  const grade = hits => score({cases:[c]}, 'rank', [{id: c.id, hits}]).grades[0]
  const [first] = c.sets[0]
  assert(grade([first]).first && !grade([first]).complete)
  for (const hits of [[first,first], [0], [1,2,3,4], [6], ['1'], null]) assert(!grade(hits).valid)
  const long = {...c, events: [{source: 1, text: 'é'.repeat(1201)}]}
  assert(!score({cases:[long]}, 'rank', [{id:c.id, hits:[1]}]).grades[0].valid)
  assert.throws(() => score(data, 'rank', predictions.slice(1)), /one row/)
  assert.throws(() => score(data, 'rank', predictions.with(0, predictions[1])), /Duplicate/)
  assert.throws(() => score(data, 'rank', predictions.with(0, {id:'fake'})), /Missing case/)
})

test('answers distinguish correct claims, sufficient citations and available evidence', () => {
  const correct = answers(data.cases)
  const base = data.cases.filter(c => c.variant === 'base')
  const fixed = data.cases.map(c => ({...answers([base.find(b => b.name === c.name)])[0], id: c.id}))
  const {totals} = score(data, 'answer', fixed)
  assert.deepEqual(totals.change, [0,16])
  assert.deepEqual(totals.noise, [16,16])
  assert.deepEqual(totals.gap, [0,16])
  const perfect = score(data, 'answer', correct.map(row => ({...row, seen:row.sources})))
  for (const [passed, total] of Object.values(perfect.totals)) assert.equal(passed, total)
  assert.deepEqual(perfect.totals.conflict, [4,4])
  const hidden = score(data, 'answer', correct.map(row => ({...row, seen:[]})))
  assert.deepEqual(hidden.totals.grounded, [64,64])
  assert.deepEqual(hidden.totals.delivered, [12,64])
  const wrong = score(data, 'answer', correct.map(row => ({...row, sources:[]})))
  assert.equal(wrong.totals.correct[0], 64)
  assert.equal(wrong.totals.grounded[0], 12)
  const strings = score(data, 'answer', correct.map(row => ({...row, result:String(row.result)})))
  assert.deepEqual(strings.totals.known, [0,48])
})

test('reader diagnostics separate missing evidence from errors with complete evidence', () => {
  const rows = answers(data.cases).map(row => ({...row, seen:row.sources}))
  const partial = rows.find(row => row.sources.length > 1)
  partial.seen = partial.sources.slice(1)
  const packets = rows.map((row, i) => row.seen.map(n => data.cases[i].events[n - 1]))
  function counts() {
    const run = external('reader', rows.toReversed(), 'answer')
    Object.assign(run.manifest, {source:'retrieved', packetHash:digest(packets)})
    return JSON.parse(report(data, [run], 'json').output).systems[0].totals
  }
  const before = counts()
  assert.deepEqual(before.sufficient, [51,51])
  assert.deepEqual(before.abstained, [12,13])
  Object.assign(partial, {result:'unknown', sources:[]})
  rows.find(row => row.result === 'conflict').sources = []
  const after = counts()
  assert.deepEqual(after.abstained, [13,13])
  assert.deepEqual(after.sufficient, [50,51])
})

test('a later deletion cannot hide duplicates or a lost correction', () => {
  const item = data.states[0]
  const {id, events, correction} = item
  const corrected = events.with(correction.source-1, correction)
  const snapshots = {
    load: snapshot(events), repeat: snapshot(events.toReversed()), correct: snapshot(corrected),
    forget: snapshot(events.filter(e => e.source !== correction.source))
  }
  const grade = edits => score({states:[item]}, 'state', [{id, snapshots:{...snapshots, ...edits}}]).grades[0]
  assert(grade({}).persisted)
  for (const phase of phases) assert(!grade({[phase]:snapshot([...events, correction])}).persisted)
  assert(!grade({correct:snapshots.load}).correct)
  assert(!grade({forget:snapshots.correct}).forget)
  assert(!grade({forget:null}).valid)
})

test('paired comparison catches offsetting regressions and verifies provenance', () => {
  const rows = rank(data.cases)
  const [a,b] = rows.filter(r => r.hits.length)
  const drop = row => rows.with(rows.indexOf(row), {id:row.id, hits:[]})
  const base = external('base', drop(a))
  const candidate = external('next', drop(b))
  const {output, regressed} = report(data, [base,candidate], 'json')
  assert(regressed)
  const {systems, pairs:[pair]} = JSON.parse(output)
  assert.deepEqual(systems[0].totals, systems[1].totals)
  assert.deepEqual(pair.wins, [a.id])
  assert.deepEqual(pair.losses, [b.id])
  assert.throws(() => report(data, [base,base], 'csv'), /distinct/)
  assert.throws(() => report(data, [base,external('reader', answers(data.cases), 'answer')], 'html'), /mix tracks/)
  for (const key of ['runner','scorer','timeout','predictions','suite']) {
    const other = structuredClone(candidate)
    other.manifest[key] = 'changed'
    assert.throws(() => report(data, [base,other], 'json'))
  }
  candidate.rows[0].hits = ['modified']
  assert.throws(() => verify(candidate, data), /checksum/)
})

test('reports separate single-note retrieval and account for cached input once', () => {
  const rows = rank(data.cases).map(row => ({...row, usage:{input:10,cached:4,output:2}}))
  const results = () => JSON.parse(report(data, [external('usage', rows)], 'json').output).systems[0]
  const {totals, stats} = results()
  assert.deepEqual(totals.single, [23,23])
  assert.deepEqual(totals.multiple, [29,29])
  assert.equal(stats.tokens, 64 * 12)
  assert.equal(stats.uncached, 64 * 6)
  rows[0].usage.cached = 12
  assert.throws(results, /Invalid usage/)
  delete rows[0].usage
  assert.equal(results().stats.tokens, null)
})

test('CLI imports JSONL from stdin, reports and gates without overwriting', t => {
  const cwd = temp(t)
  const rows = rank(data.cases)
  const input = () => rows.map(row => JSON.stringify(row)).join('\n')
  const save = name => ['score','rank','-','--out',name,'--label',name]
  cli(cwd, save('reference'), 0, input())
  cli(cwd, save('reference'), 2, input())
  const row = rows.find(row => row.hits.length)
  row.hits = []
  cli(cwd, save('candidate'), 0, input())
  const compare = ['report','reference','candidate']
  assert.match(cli(cwd, [...compare, '--gate'], 1).stderr, new RegExp(row.id))
  assert.match(cli(cwd, compare).stdout, /51\/52/)
  assert.match(cli(cwd, [...compare,'--format','html']).stdout, /scope="row"/)
  assert.equal(cli(cwd, [...compare,'--format','csv']).stdout.trim().split('\n').length, 129)
  delete row.hits
  cli(cwd, save('failed'), 1, input())
  rows.pop()
  cli(cwd, save('missing'), 2, input())
})

test('real subprocesses persist state and supply only the selected reader context', t => {
  const cwd = temp(t)
  const pack = 'small.json'
  fs.writeFileSync(path.join(cwd, pack), JSON.stringify(require('../packs/standard.json').slice(0,1)))
  const small = suite({pack:path.join(cwd, pack)})
  const collect = (mode, adapter, file, ...args) => {
    cli(cwd, ['run',mode,adapter,'--pack',pack,'--out',file,...args])
    return load(path.join(cwd, file))
  }
  const state = collect('state','recent','saved')
  assert.deepEqual(verify(state, small).totals.persisted, [1,1])
  assert.equal(state.rows[0].calls, 8)
  const large = suite({pack:path.join(cwd, pack), extra:1000})
  const bulk = collect('state','recent','large','--extra','1000')
  assert.deepEqual(verify(bulk, large).totals.persisted, [1,1])
  const search = collect('rank','overlap','ranked')
  assert(search.rows.every(r => r.calls === 2))
  const reader = collect('answer','abstain','reader','--context','ranked')
  assert.deepEqual(verify(reader, small).totals.correct, [1,4])
  assert.deepEqual(reader.rows.map(r => r.seen), search.rows.map(r => r.hits))
  assert(reader.rows.every(r => r.calls === 1))
  assert(readerPackets(small, 'empty').packets.every(events => !events.length))
  assert.deepEqual(readerPackets(small, 'support').packets.map(es => es.map(e => e.source)), small.cases.map(c => c.sets[0]))
  reader.rows[0].seen = []
  reader.manifest.predictions = digest(reader.rows)
  assert.throws(() => verify(reader, small), /packet checksum/)
  cli(cwd, ['run','rank','recent','--pack',pack,'--timeout','1','--out','late'], 1)
  assert(load(path.join(cwd, 'late')).rows.every(row => row.error === 'timeout'))
})
