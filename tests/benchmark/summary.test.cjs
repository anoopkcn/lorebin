const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {spawnSync} = require('node:child_process')
const {suite, digest} = require('../../benchmark/suite.cjs')
const {manifest} = require('../../benchmark/run.cjs')
const {summarize} = require('../../benchmark/report.cjs')
const {mistype, typoSuite} = require('./measure.cjs')
const {summary, render, compareProbes} = require('./summary.cjs')

function temp(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'benchmark-report-'))
  t.after(() => fs.rmSync(dir, {recursive:true, force:true}))
  return dir
}

function replay(data, predict, encoding) {
  const rows = data.cases.map(item => ({id:item.id, hits:item.sets[0], stdout:'', bytes:20, tokens:4,
    unrelated:item.variant === 'base' ? {id:item.id, hits:[]} : undefined, ...predict(item)})).reverse()
  const meta = manifest(data, 'rank', 'test', {external:true, encoding, predictions:digest(rows)})
  return {data, rank:summarize(data, {manifest:meta, rows})}
}

test('spelling pairs use the history and variant even when sorted IDs and result rows differ', t => {
  const data = suite()
  const clean = replay(data, () => ({}), 'o200k_base')
  const typo = replay(typoSuite(temp(t)), item => {
    const source = data.cases.find(c => item.name === c.name && item.variant === c.variant)
    assert.deepEqual(item.events, source.events)
    assert.deepEqual(item.sets, source.sets)
    const {word, typo} = mistype(source.question)
    const lost = item.name === 'linked-evidence' && item.variant === 'base'
    return lost ? {hits:[], stdout:'Spelling: wrong -> other\n'} : {stdout:'Spelling: ' + typo + ' -> ' + word + '\n'}
  }, 'o200k_base')
  const result = summary(clean, typo)
  assert.deepEqual(result.spelling, {corrected:[63,64], same:[63,64],
    lostFirst:['linked-evidence/base'], lostComplete:['linked-evidence/base']})
  assert.equal(result.clean.perSuccess, 256/52)
  assert.equal(result.typo.perSuccess, 256/51)
  assert.doesNotMatch(render(result), /Est\. tokens|## Reader/)
})

test('unrelated probes are separate from missing evidence and zero successes have no cost ratio', t => {
  const clean = replay(suite(), item => ({hits:[1], unrelated:item.variant === 'base' ? {id:item.id, hits:[1,2]} : undefined}))
  const typo = replay(typoSuite(temp(t)), () => ({hits:[]}))
  const result = summary(clean, typo)
  assert.deepEqual(result.unrelated, {empty:[0,16], irrelevant:32})
  assert.deepEqual(result.clean.empty, [0,12])
  assert.deepEqual(result.typo.empty, [12,12])
  assert.equal(result.typo.perSuccess, null)
  assert.equal(result.clean.tokens, 320)
  assert.match(render(result), /Est\. tokens/)
})

test('a newly noisy history counts as a regression even when another clears up', () => {
  const data = suite()
  const run = name => replay(data, item => item.variant === 'base' && item.name === name ?
    {unrelated:{id:item.id, hits:[1]}} : {}).rank
  const pair = compareProbes(data, run('rollback'), run('approval'))
  assert.deepEqual(pair.gains, ['rollback'])
  assert.deepEqual(pair.losses, ['approval'])
})

test('reader requires a key before collecting data or creating its output directory', t => {
  const dir = path.join(temp(t), 'results')
  const child = spawnSync(process.execPath, [path.join(__dirname,'compare.cjs'), 'run', process.execPath, '--reader', dir],
    {encoding:'utf8', env:{...process.env, OPENAI_API_KEY:''}})
  assert.equal(child.status, 1)
  assert.match(child.stderr, /OPENAI_API_KEY/)
  assert(!fs.existsSync(dir))
})

test('reader needs visible support and an empty citation list on gaps', t => {
  const clean = replay(suite(), () => ({}))
  const typo = replay(typoSuite(temp(t)), () => ({}))
  for (const run of [clean, typo]) {
    const rows = run.data.cases.map(({id, result, sets}) => ({
      id, result, sources:sets[0], visible:sets[0], calls:1, usage:{input:120, cached:0, output:20}
    }))
    const hidden = rows.find(row => row.sources.length)
    hidden.visible = []
    hidden.calls++
    rows.find(row => row.result === 'unknown').sources = [1]
    const meta = manifest(run.data, 'answer', 'test', {external:true, predictions:digest(rows)})
    run.answers = summarize(run.data, {manifest:meta, rows})
  }
  const result = summary(clean, typo)
  assert.deepEqual(result.clean.reader.cited, [62,64])
  assert.deepEqual(result.clean.reader.abstained, [11,12])
  assert.equal(result.typo.reader.followUps, 1)
  assert.equal(result.typo.reader.tokens, 64*140)
})
