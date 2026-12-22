const assert = require('node:assert/strict')
const {execFileSync, spawnSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {isDeepStrictEqual} = require('node:util')
const {extractProject} = require('./cases.cjs')
const {environment, limit, maxBytes, bm25} = require('./methods.cjs')
const diffs = require('../cases/diffs.json')

function session(binary, dir, home) {
  fs.mkdirSync(home, {recursive: true})
  const options = {cwd: dir, env: environment(home), encoding: 'utf8', maxBuffer: 1 << 26, stdio: ['ignore', 'pipe', 'pipe']}
  const call = (...args) => {
    const child = spawnSync(binary, ['--root', dir, ...args], options)
    if (child.error) throw child.error
    return child
  }
  const read = (...args) => {
    const child = call(...args, '--json')
    assert.equal(child.status, 0, `lorebin ${args.join(' ')}: ${child.stderr}`)
    return JSON.parse(child.stdout).result
  }
  return {call, read}
}

const pick = (value, keys) => Object.fromEntries(keys.map(key => [key, value?.[key] ?? null]))

function decide(binary, dir, home) {
  fs.mkdirSync(dir, {recursive: true})
  const {read} = session(binary, dir, home)
  read('project', '--init')
  const rows = []
  const check = (id, kind, args, expected) => {
    const actual = pick(read(...args), Object.keys(expected))
    if (Array.isArray(actual.ids)) actual.ids.sort()
    if (expected.ids) expected.ids.sort()
    rows.push({area: 'decide', kind, id: 'decide-' + id, expected, actual, grade: {correct: isDeepStrictEqual(actual, expected)}})
  }
  const none = {status: 'unknown', data: null}
  const on = (...pairs) => pairs.flatMap(pair => ['--context', pair])
  const rule = (title, subject, data, ...rest) => read('add', title, '--type', 'rule', '--subject', subject, '--data', JSON.stringify(data), '--rationale', 'Agreed', ...rest).id
  const cache = (...pairs) => ['resolve', 'cache.lifetime', ...on(...pairs)]

  read('add', 'Suggested lifetime', '--type', 'fact', '--subject', 'cache.lifetime', '--data', '{"minutes":90}')
  check('fact-only', 'unknown', cache('env=production'), none)
  read('add', 'Pending lifetime', '--type', 'rule', '--subject', 'cache.lifetime', '--data', '{"minutes":70}', '--inbox', '--message', 'Proposal')
  check('pending-rule', 'unknown', cache('env=production'), none)
  const live = rule('Production lifetime', 'cache.lifetime', {minutes: 15}, ...on('env=production'))
  check('missing-condition', 'unknown', cache(), {...none, missing: ['env']})
  check('other-condition', 'unknown', cache('env=staging'), none)
  check('approved-rule', 'value', cache('env=production'), {status: 'resolved', data: {minutes: 15}, ids: [live]})
  check('extra-condition', 'value', cache('env=production', 'tier=gold'), {status: 'resolved', data: {minutes: 15}, ids: [live]})
  const eu = rule('EU lifetime', 'cache.lifetime', {minutes: 10}, ...on('env=production', 'region=eu'), '--extends', live)
  check('possible-exception', 'unknown', cache('env=production'), {...none, missing: ['region']})
  check('exception-applies', 'value', cache('env=production', 'region=eu'), {status: 'resolved', data: {minutes: 10}, ids: [eu]})
  check('exception-elsewhere', 'value', cache('env=production', 'region=us'), {status: 'resolved', data: {minutes: 15}, ids: [live]})
  rule('Another EU lifetime', 'cache.lifetime', {minutes: 20}, ...on('env=production', 'region=eu'))
  check('competing-exceptions', 'conflict', cache('env=production', 'region=eu'), {status: 'conflict', data: null})

  const old = rule('Three retries', 'upload.retries', {count: 3})
  const current = rule('Five retries', 'upload.retries', {count: 5}, '--supersedes', old)
  check('replaced-rule', 'value', ['resolve', 'upload.retries'], {status: 'resolved', data: {count: 5}, ids: [current]})
  const first = rule('Eight workers', 'import.workers', {workers: 8, mode: 'batch'})
  const second = rule('Workers for imports', 'import.workers', {mode: 'batch', workers: 8})
  check('agreeing-rules', 'value', ['resolve', 'import.workers'], {status: 'resolved', data: {workers: 8, mode: 'batch'}, ids: [first, second]})
  rule('Small pages', 'export.page', {rows: 50, order: 'asc'})
  rule('Large pages', 'export.page', {rows: 500, order: 'asc'})
  check('partly-agreeing-rules', 'conflict', ['resolve', 'export.page'], {status: 'conflict', data: null})
  check('unknown-subject', 'unknown', ['resolve', 'export.format'], none)

  const run = (id, producer = 'bench') => ['--subject', 'import.csv', '--producer', producer, '--run', id]
  const linux = on('platform=linux')
  const note = (title, ...args) => read('add', title, '--type', 'note', ...args)
  const metric = (name, event = 'end', where = linux) => ['recall', ...run('trial'), ...where, '--event', event, '--metric', name]
  const elapsed = ['recall', ...run('trial'), ...linux, '--from', 'start', '--to', 'end', '--metric', 'time']
  const missing = {status: 'unknown', value: null, unit: null}
  note('Start', ...run('trial'), ...linux, '--event', 'start', '--metric', 'time=100', '--unit', 'utc_s')
  check('missing-endpoint', 'unknown', elapsed, missing)
  const end = ['--event', 'end', '--data', '{"rows":42,"time":{"value":102000,"unit":"utc_ms"}}']
  note('Other producer', ...run('trial', 'worker'), ...linux, ...end)
  check('other-producer', 'unknown', elapsed, missing)
  note('Other run', ...run('warm'), ...linux, ...end)
  check('other-run', 'unknown', elapsed, missing)
  note('Other platform', ...run('trial'), ...on('platform=macos'), ...end)
  check('other-platform', 'unknown', elapsed, missing)
  note('End', ...run('trial'), ...linux, ...end)
  check('ambiguous-platform', 'unknown', metric('rows', 'end', []), missing)
  check('missing-metric', 'unknown', metric('bytes'), missing)
  check('missing-event', 'unknown', metric('rows', 'retry'), missing)
  check('elapsed-time', 'value', elapsed, {status: 'resolved', value: 2, unit: 's'})
  check('measured-rows', 'value', metric('rows'), {status: 'resolved', value: 42, unit: null})
  note('Disputed rows', ...run('trial'), ...linux, '--event', 'end', '--metric', 'rows=41')
  check('disputed-rows', 'conflict', metric('rows'), {status: 'conflict', value: null, unit: null})
  return rows
}

function checkoutProject(dir) {
  extractProject(dir, '.')
  const git = (...args) => execFileSync('git', ['-C', dir, '-c', 'user.name=Tester', '-c', 'user.email=tester@example.invalid', '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', ...args], {stdio: 'pipe'})
  git('init', '--quiet')
  git('add', '-A')
  git('commit', '--quiet', '-m', 'Import')
}

function withEdit(dir, {id, file, from, to}, work) {
  const target = path.join(dir, file)
  const text = fs.readFileSync(target, 'utf8')
  assert.equal(text.split(from).length, 2, id + ': the edited text must occur once')
  fs.writeFileSync(target, text.replace(from, () => to))
  try {
    return work()
  } finally {
    fs.writeFileSync(target, text)
  }
}

function gradeDiff(item, records) {
  const found = records.slice(0, limit)
  return {found: item.sources.some(id => found.includes(id)), first: item.sources.includes(found[0])}
}

function reviewDiffs(name, binary, dir, home) {
  const {read} = session(binary, dir, home)
  read('sync')
  return diffs.map(item => withEdit(dir, item, () => {
    const {matches} = read('review', '--diff', '--limit', String(limit), '--max-bytes', String(maxBytes))
    const records = matches.map(match => match.record.id)
    return {area: 'notice', kind: 'diff', id: 'diff-' + item.id, method: name, records, grade: gradeDiff(item, records)}
  }))
}

function diffBaselines(dir) {
  const base = path.join(dir, '.lorebin/records')
  const records = fs.readdirSync(base).map(id => {
    const text = fs.readFileSync(path.join(base, id, 'RECORD.md'), 'utf8')
    const files = [...text.matchAll(/^- FILES: (.*)$/gm)].flatMap(match => match[1].split(',').map(file => file.trim()))
    return {id, files, created: text.match(/^- CREATED: (.*)$/m)?.[1] ?? ''}
  }).sort((a, b) => a.created < b.created ? 1 : -1)
  const search = bm25(dir)
  return diffs.flatMap(item => {
    const byFile = records.filter(record => record.files.includes(item.file)).slice(0, limit).map(record => record.id)
    const byWords = search(item.from + '\n' + item.to).map(result => result.id)
    return [['file-path', byFile], ['bm25', byWords]].map(([method, ids]) => ({
      area: 'notice', kind: 'diff', id: 'diff-' + item.id, method, records: ids, grade: gradeDiff(item, ids)
    }))
  })
}

function triggers(binary, dir, home) {
  fs.mkdirSync(dir, {recursive: true})
  const {read} = session(binary, dir, home)
  read('project', '--init')
  const rows = []
  const day = offset => new Date(Date.now() + offset * 86400000).toISOString().slice(0, 10)
  const plan = (title, context, ...args) => {
    const {id} = read('add', title, '--type', 'fact', ...context)
    return {id, action: read('timeline', id, '--plan', 'verify', ...args).id}
  }
  const check = (id, target, args, ready) => {
    const entry = read('list', '--needs-me', ...args).records.find(item => item.action_id === target.action)
    const actual = Boolean(entry?.ready)
    rows.push({area: 'notice', kind: ready ? 'due' : 'not-due', id: 'trigger-' + id, expected: ready, actual, grade: {correct: actual === ready}})
  }
  const zig = plan('Compiler limit', ['--context', 'tool.zig=0.17.1'], '--changed', 'tool.zig')
  check('changed-tool', zig, ['--tool', 'zig=0.18.0'], true)
  check('same-tool', zig, ['--tool', 'zig=0.17.1'], false)
  check('unknown-tool', zig, [], false)
  check('other-tool', zig, ['--tool', 'node=24'], false)
  const sqlite = plan('Database limit', [], '--changed', 'dependency.sqlite=3.51')
  check('changed-dependency', sqlite, ['--dependency', 'sqlite=3.52'], true)
  check('same-dependency', sqlite, ['--dependency', 'sqlite=3.51'], false)
  const region = plan('Region limit', ['--context', 'region=eu'], '--changed', 'region')
  check('changed-context', region, ['--context', 'region=us'], true)
  check('same-context', region, ['--context', 'region=eu'], false)
  check('past-date', plan('Old promise', [], '--due', day(-2)), [], true)
  check('future-date', plan('New promise', [], '--due', day(30)), [], false)
  const task = read('add', 'Ship the importer').id
  const after = plan('Importer claim', [], '--closed', task)
  check('open-task', after, [], false)
  const claim = read('claim', task).attempt.id
  read('finish', claim, '--message', 'Done')
  check('closed-task', after, [], true)
  const late = plan('Overdue but unchanged', ['--context', 'tool.git=2.50'], '--changed', 'tool.git', '--due', day(-2))
  check('overdue-same-tool', late, ['--tool', 'git=2.50'], false)
  check('overdue-changed-tool', late, ['--tool', 'git=2.51'], true)
  return rows
}

module.exports = {session, decide, checkoutProject, reviewDiffs, diffBaselines, triggers, diffs}
