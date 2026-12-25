const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {initProject, writeRecord, filler} = require('./cases.cjs')
const {withTemp} = require('./run.cjs')
const {environment} = require('./methods.cjs')
const {percentile} = require('./score.cjs')

const {values} = parseArgs({options: {
  baseline: {type: 'string'},
  lorebin: {type: 'string', default: path.resolve(__dirname, '../../zig-out/bin/lorebin')},
  size: {type: 'string', default: '50000'},
  repeats: {type: 'string', default: '9'}
}})
const size = Number(values.size)
const repeats = Number(values.repeats)
assert(values.baseline, 'Supply --baseline PATH_TO_OLDER_LOREBIN')
assert(Number.isSafeInteger(size) && size > 0 && Number.isSafeInteger(repeats) && repeats > 0)

const question = 'How long did the worker trial take in seconds with 32 threads and was it network limited'
const commands = [
  ['List notes', 'list', '--records', '--type', 'note', '--limit', '30'],
  ['List by tag', 'list', '--records', '--tag', 'large-deploy', '--limit', '30'],
  ['Filtered', 'recall', '--type', 'note', question],
  ['Short', 'recall', 'trial'],
  ['Long', 'recall', question],
  ['Expanded', 'recall', '--expand', question]
]

function fixture(home, binary) {
  const cwd = path.join(home, 'store')
  const env = environment(home)
  const run = args => execFileSync(binary, args, {cwd, env})
  initProject(cwd)
  const count = size + 12
  for (let i = 1; i <= count; i++) {
    const record = filler(i)
    if (Math.floor(i * 12 / count) !== Math.floor((i - 1) * 12 / count)) {
      record.type = 'note'
      record.fields = ['TAGS: large-deploy']
    }
    writeRecord(cwd, record, i)
  }
  run(['sync'])
  return run
}

withTemp(home => {
  const builds = [values.baseline, values.lorebin].map((binary, i) => fixture(path.join(home, String(i)), fs.realpathSync(binary)))
  console.log(`${size} facts and 12 notes, median of ${repeats} CLI calls in ms`)
  const results = []
  for (const [command, ...args] of commands) {
    let expected
    for (const mode of ['unprimed', 'repeat']) {
      const flags = mode === 'unprimed' ? ['--read-only', '--json'] : ['--json']
      const times = [[], []]
      for (let round = 0; round <= repeats; round++) {
        for (const i of [round % 2, 1 - round % 2]) {
          const start = performance.now()
          const output = builds[i]([...args, ...flags])
          const elapsed = performance.now() - start
          expected ??= output
          assert(output.equals(expected), `${command} output changed in ${mode} run ${round}`)
          if (round) times[i].push(elapsed)
        }
      }
      const [before, after] = times.map(samples => percentile(samples, 0.5))
      results.push({command, mode, before: before.toFixed(2), after: after.toFixed(2), speedup: (before / after).toFixed(2)})
    }
  }
  console.table(results)
})
