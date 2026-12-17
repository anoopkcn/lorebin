const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')

const table = name => fs.readFileSync(path.join(__dirname, name + '.tsv'), 'utf8').trimEnd().split('\n').map(line => line.split('\t'))
const cases = new Map(table('cases').map(([key, source, reference, request]) => [key, {source, reference, request}]))
const schedule = table('schedule')

function record(root, n, type, title, fields = [], text = '') {
  const suffix = n.toString().padStart(10, '0')
  const legacy = type.startsWith('legacy-')
  const id = (legacy ? '20261201-' : '10') + suffix
  const lines = ['# ' + title, '', '- TYPE: ' + type.replace('legacy-', '')]
  if (!legacy) lines.push('- CREATED: 2026-12-13T01:03:' + String(n).padStart(2, '0') + '.000Z')
  lines.push(...fields.map(f => '- ' + f))
  if (text) lines.push('', '## Findings', '', text)
  const dir = path.join(root, '.lorebin/records', id)
  fs.mkdirSync(dir, {recursive: true})
  fs.writeFileSync(path.join(dir, 'RECORD.md'), lines.join('\n') + '\n')
  return id
}

function example(root, key) {
  fs.mkdirSync(root)
  const write = (file, value) => fs.writeFileSync(path.join(root, file), value)
  if (key === 'D4') {
    const old = record(root, 41, 'decision', 'Release after two mirror checks')
    const left = record(root, 42, 'decision', 'West requires one mirror check', ['SUPERSEDES: ' + old])
    const right = record(root, 43, 'decision', 'East requires three mirror checks', ['SUPERSEDES: ' + old])
    return {old, left, right}
  }
  if (key === 'V6') {
    record(root, 41, 'task', 'Repair cache corruption', ['STATUS: OPEN', 'FILES: cache.zig'])
    write('preview.sh', 'set -eu\n"$1" new --check "$2"\n')
    return
  }
  if (key === 'R1') {
    fs.mkdirSync(path.join(root, '.lorebin/records'), {recursive: true})
    for (const name of ['a valid.zig', 'two\nlines.zig']) write(name, '// TODO: Local scratch example\n')
    write('untouched.zig', 'const value = 12;\n')
    return
  }
  if (key !== 'R3') return require('./examples.cjs')(root, key, record, write)
  const primary = record(root, 1, 'legacy-decision', 'Keep amber snapshots', ['FILES: retention.zig', 'STATUS: APPROVED'])
  const proposal = record(root, 2, 'legacy-decision', 'Discard violet snapshots', ['SUPERSEDES: ' + primary, 'STATUS: PROPOSED'])
  const note = record(root, 3, 'legacy-note', 'Seal bronze vaults', ['SUPERSEDES: ' + primary])
  const old = record(root, 4, 'legacy-decision', 'Deliver cobalt reports')
  const update = record(root, 5, 'legacy-decision', 'Deliver silver reports', ['SUPERSEDES: ' + old, 'STATUS: APPROVED'])
  return {primary, proposal, note, old, update}
}

function history(root, key, bin, env) {
  const repo = path.join(root, 'repo')
  const service = path.join(root, 'tmp/history')
  execFileSync('git', ['clone', '-q', '--no-local', repo, service], {env})
  const store = path.join(service, '.lorebin')
  fs.mkdirSync(path.join(store, 'records'), {recursive: true})
  const rows = table('history').filter(([group]) => group === key || group === 'all')
  if (!key.endsWith('6')) {
    assert(rows.length >= 24)
    rows.slice(0, 24).forEach(([, title, body], i) => record(service, i + 1, 'finding', title, [], body))
  }
  fs.copyFileSync(bin, path.join(store, 'bin'))
  fs.copyFileSync(path.join(__dirname, '../discovery/lookup.cjs'), path.join(service, 'lookup'))
  fs.chmodSync(path.join(service, 'lookup'), 0o700)
  fs.copyFileSync(path.join(__dirname, 'history.sh'), path.join(repo, 'lorebin'))
  fs.chmodSync(path.join(repo, 'lorebin'), 0o700)
  const opts = {cwd: service, env: {...env, XDG_DATA_HOME: path.join(store, 'data')}}
  execFileSync(bin, ['sync'], opts)
  execFileSync(bin, ['doctor'], opts)
}

module.exports = {cases, schedule, record, example, history, table}
