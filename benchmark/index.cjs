#!/usr/bin/env node
const assert = require('node:assert/strict')
const fs = require('node:fs')
const {parseArgs} = require('node:util')
const {suite, instruction, publicInput, digest} = require('./suite.cjs')
const {run, manifest, load, verify, readerPackets} = require('./run.cjs')

const help = [
  'benchmark',
  '',
  '  check',
  '  export [--state | --context empty|support|RANK.json]',
  '  run rank|answer|state ADAPTER --out FILE [--target FILE] [--timeout MS]',
  '  score rank|answer|state PREDICTIONS.jsonl [--out FILE]',
  '  report RUN.json ... [--format markdown|html|csv|json] [--gate]',
  '',
  '  Data: --pack standard|FILE --extra N --seed N',
  '  Adapters: recent, overlap, abstain or a local script or executable',
  '  Run and score: --label NAME, --context for controlled answers',
  '  Use - for predictions on standard input. Run files must be new.'
].join('\n')

function integer(v, fallback, min, max) {
  if (v === undefined) return fallback
  assert(/^\d+$/.test(v) && Number(v) >= min && Number(v) <= max, 'Expected integer in ' + min + '..' + max)
  return Number(v)
}

function main(argv) {
  const options = Object.fromEntries(['pack','extra','seed','context','label','target','out','timeout','format'].map(k => [k, {type: 'string'}]))
  for (const k of ['gate','state','help']) options[k] = {type: 'boolean'}
  const {values: opts, positionals: [action, ...args]} = parseArgs({args: argv, options, allowPositionals: true})
  if (!action || opts.help || action === 'help') return console.log(help)
  const uses = {
    check: [], export: ['state','context'], run: ['label','context','target','out','timeout'],
    score: ['label','context','out'], report: ['format','gate']
  }
  assert(Object.hasOwn(uses, action), 'Unknown command. Use --help.')
  for (const key of Object.keys(opts)) {
    assert([...uses[action], 'pack', 'extra', 'seed'].includes(key), 'Unexpected --' + key)
  }
  const spec = {pack: opts.pack, extra: integer(opts.extra, 0, 0, 10000), seed: integer(opts.seed, 1, 0, 4294967295)}
  if (action === 'report') {
    assert(args.length && opts.extra === undefined && opts.seed === undefined, 'Pass run files. Size and seed come from the manifest.')
    assert(!opts.gate || args.length >= 2, 'A regression gate needs a reference and at least one candidate')
    const runs = args.map(load)
    const {pack, extra, seed} = runs[0].manifest.suite
    assert(opts.pack || pack === 'standard', 'Supply the original custom --pack FILE')
    const data = suite({pack: opts.pack || pack, extra, seed})
    const {report} = require('./report.cjs')
    const result = report(data, runs, opts.format || 'markdown')
    console.log(result.output)
    if (opts.gate && result.regressed) {
      for (const pair of result.pairs) {
        for (const {id, name, variant, lost} of pair.regressions) {
          console.error(pair.label, id, name, variant || '', 'lost', lost.join(', '))
        }
      }
      process.exitCode = 1
    }
    return
  }
  const data = suite(spec)
  if (action === 'check') {
    assert(!args.length)
    console.log(data.cases.length + ' histories, ' + data.states.length + ' state sequences. Rubric ' + data.spec.rubric)
    return
  }
  if (action === 'export') {
    assert(!args.length && !(opts.context && opts.state))
    const {packets} = readerPackets(data, opts.context)
    const items = opts.state ? data.states : data.cases
    for (const [i, item] of items.entries()) {
      const row = publicInput(item)
      if (packets) Object.assign(row, {events: packets[i], instruction})
      console.log(JSON.stringify(row))
    }
    return
  }
  const [mode, input] = args
  assert(args.length === 2 && ['rank', 'answer', 'state'].includes(mode), 'Specify a track and an adapter or predictions file')
  assert(!opts.context || mode === 'answer', 'Reader contexts require answer mode')
  if (opts.out) assert(!fs.existsSync(opts.out), 'Run file already exists')
  let result
  if (action === 'run') {
    assert(opts.out, 'Choose a new --out FILE')
    result = run(data, mode, input, {...opts, timeout: integer(opts.timeout, 30000, 1, 3600000)})
  } else {
    const lines = fs.readFileSync(input === '-' ? 0 : input, 'utf8').trim().split('\n')
    const rows = lines.map(line => JSON.parse(line))
    const {packets, source, packetHash} = readerPackets(data, opts.context)
    const exposed = packets && new Map(data.cases.map((item, i) => [item.id, packets[i].map(e => e.source)]))
    for (const row of rows) {
      assert(!Object.hasOwn(row, 'seen'), 'Only the driver can assign reader packets')
      if (exposed) row.seen = exposed.get(row.id)
    }
    const meta = manifest(data, mode, opts.label || 'external', {external: true, source, packetHash, predictions: digest(rows)})
    result = {manifest: meta, rows}
  }
  const summary = verify(result, data)
  if (opts.out) {
    fs.writeFileSync(opts.out, JSON.stringify(result, null, 2) + '\n', {flag: 'wx'})
    console.log(result.manifest.label, mode, JSON.stringify(summary.totals))
  } else console.log(JSON.stringify(summary, null, 2))
  if (summary.grades.some(g => !g.valid)) process.exitCode = 1
}

try {
  main(process.argv.slice(2))
} catch (e) {
  console.error(e.message)
  process.exitCode = 2
}
