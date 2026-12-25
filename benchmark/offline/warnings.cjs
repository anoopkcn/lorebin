const assert = require('node:assert/strict')
const path = require('node:path')
const {isDeepStrictEqual, parseArgs} = require('node:util')
const {extractProject, project} = require('./cases.cjs')
const {withTemp} = require('./run.cjs')
const {session} = require('./structured.cjs')
const pairs = require('../cases/warnings.json')

function results(binary, dir, home, cases, controls) {
  const {read, call} = session(path.resolve(binary), dir, home)
  read('sync')
  const rows = []
  function ask(question, ...flags) {
    const args = ['recall', '--local', ...flags, question]
    const {weak = false, ...json} = read(...args)
    const {status, stdout, stderr} = call(...args)
    assert.equal(status, 0, stderr)
    assert.equal(/^Weak matches: /m.test(stdout), weak, question)
    const text = stdout.replace(/^Weak matches: .*\n\n/m, '')
    const ids = ['matches', 'linked', 'leads'].map(key => (json[key] ?? []).map(item => item.record.id))
    rows.push({ids, json, text})
    return {weak, matches: ids[0]}
  }

  const score = {pairs: cases.length, found: 0, falseWarnings: 0, detected: 0}
  for (const {supported, unsupported, source} of cases) {
    const answer = ask(supported)
    if (answer.matches.includes(source)) {
      score.found++
      if (answer.weak) score.falseWarnings++
    }
    const other = ask(unsupported)
    if (other.weak || !other.matches.length) score.detected++
    ask(supported, '--expand')
    ask(unsupported, '--expand')
  }
  for (const question of controls) {
    ask(question)
    ask(question, '--expand')
  }
  return {score, rows}
}

const {values} = parseArgs({options: {
  baseline: {type: 'string'}, lorebin: {type: 'string', default: 'zig-out/bin/lorebin'}, held: {type: 'boolean'}
}})
assert(values.baseline, 'Use --baseline PATH')
withTemp(home => {
  const dir = path.join(home, 'project')
  extractProject(dir)
  const run = (binary, name) => results(binary, dir, path.join(home, name),
    values.held ? pairs.held : pairs.open, values.held ? [] : project.unanswered)
  const baseline = run(values.baseline, 'baseline')
  const candidate = run(values.lorebin, 'candidate')
  const changes = {ids: 0, json: 0, text: 0}
  for (const [i, row] of candidate.rows.entries()) {
    for (const key of Object.keys(changes)) {
      if (!isDeepStrictEqual(row[key], baseline.rows[i][key])) changes[key]++
    }
  }
  console.log(JSON.stringify({baseline: baseline.score, candidate: candidate.score, comparisons: candidate.rows.length, changes}, null, 2))
})
