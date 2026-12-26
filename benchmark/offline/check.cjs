const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {session} = require('./structured.cjs')

const verbs = {
  rule: {rule: 'extends', task: 'mandates', fact: 'assumes', note: 'governs'},
  task: {rule: 'implements', task: 'requires', fact: 'tests', note: 'produces'},
  fact: {rule: 'informs', task: 'guides', fact: 'qualifies', note: 'explains'},
  note: {rule: 'assesses', task: 'prompts', fact: 'supports', note: 'revisits'}
}
const types = Object.keys(verbs)
const allVerbs = types.flatMap(from => types.map(to => verbs[from][to]))

const subjects = ['csv.rows', 'cache.lifetime', 'upload.retries', 'import.workers', 'search.limit', 'queue.depth']
const conditions = ['region', 'platform', 'tool.zig', 'worker.memory', 'lane']
const neighborSubjects = ['cpu.limit', 'shard1.limit', 'disk.reads']
const neighborConditions = ['node1', 'ipv4', 'host']
const validSubjects = ['csv.columns', 'cache.size', 'upload.timeout', 'export.workers', 'queue.width', 'gpu.limit', 'shard2.limit', 'disk.writes']
const validConditions = ['country', 'runtime', 'tool.git', 'worker.threads', 'node2', 'ipv6', 'port']
const fields = {SUBJECT: 'csv.rows', CONTEXT: 'region=eu', DATA: '{"rows":5}', FILES: 'src/csv.zig', TAGS: 'import', COMMAND: 'zig build test', PRODUCER: 'bench'}
const customFields = ['PRIORITY', 'OWNER', 'TEAM', 'MILESTONE', 'REGION']

const oneEdit = {
  swap: (name, i) => name.slice(0, i) + name[i + 1] + name[i] + name.slice(i + 2),
  missing: (name, i) => name.slice(0, i) + name.slice(i + 1),
  repeated: (name, i) => name.slice(0, i) + name[i] + name.slice(i),
  replaced: (name, i) => name.slice(0, i) + (/[xX]/.test(name[i]) ? 'z' : name[i] === name[i].toUpperCase() ? 'X' : 'x') + name.slice(i + 1)
}
const twoEdits = {
  'two-missing': name => name.slice(0, 1) + name.slice(2, -2) + name.slice(-1),
  'two-replaced': (name, i) => oneEdit.replaced(oneEdit.replaced(name, i), 1)
}

function misspell(name) {
  let at = Math.max(1, name.lastIndexOf('.') + 2)
  while (at + 2 < name.length && name[at] === name[at + 1]) at++
  const out = []
  for (const [kind, edits] of [['one-edit', oneEdit], ['two-edits', twoEdits]]) {
    for (const [edit, apply] of Object.entries(edits)) {
      const changed = apply(name, at)
      if (changed !== name) out.push({kind, edit, changed})
    }
  }
  return out
}

const shapes = [
  {name: 'renamed-field', data: {row: 5, order: 'asc'}},
  {name: 'missing-field', data: {rows: 5}},
  {name: 'extra-field', data: {rows: 5, order: 'asc', unit: 'kb'}},
  {name: 'number-as-text', data: {rows: '5', order: 'asc'}},
  {name: 'text-as-number', data: {rows: 5, order: 1}},
  {name: 'number-as-list', data: {rows: [5], order: 'asc'}},
  {name: 'text-as-null', data: {rows: 5, order: null}},
  {name: 'nested-type', data: {rows: 5, order: 'asc', page: {size: 'big'}}, base: {rows: 50, order: 'desc', page: {size: 10}}},
  {name: 'list-item-type', data: {rows: 5, order: 'asc', hosts: [1]}, base: {rows: 50, order: 'desc', hosts: ['a']}}
]
const validShapes = [
  {name: 'other-values', data: {rows: 5, order: 'asc'}},
  {name: 'other-key-order', data: {order: 'asc', rows: 5}},
  {name: 'fraction', data: {rows: 0.5, order: 'asc'}}
]
const base = {rows: 50, order: 'desc'}

function check(binary, home) {
  const template = path.join(home, 'template')
  const dir = path.join(home, 'project')
  const setup = session(binary, template, path.join(home, 'home'))
  fs.mkdirSync(template)
  setup.read('project', '--init')
  const ids = {}
  for (const type of types) {
    ids[type] = [1, 2].map(n => setup.read('add', `${type} number ${n}`, '--type', type, '--message', 'Example').id)
  }
  for (const subject of [...subjects, ...neighborSubjects]) setup.read('add', 'Reading ' + subject, '--type', 'note', '--subject', subject)
  for (const name of [...conditions, ...neighborConditions]) setup.read('add', 'Reading in ' + name, '--type', 'note', '--context', name + '=one')
  setup.read('sync')
  const reset = () => {
    fs.rmSync(dir, {recursive: true, force: true})
    fs.cpSync(template, dir, {recursive: true})
  }
  const {call, read} = session(binary, dir, path.join(home, 'home'))
  const inspect = () => {
    const child = call('doctor', '--json')
    const {counts, findings} = JSON.parse(child.stdout).result
    if (counts.fix) return 'fix'
    return findings.find(item => ['unknown_field', 'contradiction', 'different_data'].includes(item.kind))?.level ?? null
  }
  reset()
  assert.equal(inspect(), null, 'The starting project must be clean')

  const rows = []
  const add = (kind, id, valid, outcome) => rows.push({area: 'check', kind, id: `check-${kind}-${id}`, valid, outcome,
    grade: valid ? {quiet: ['missed', 'review', 'improve'].includes(outcome)} : {caught: outcome !== 'missed'}})
  const attempt = (kind, id, valid, args, indexed = true) => {
    reset()
    if (!indexed) fs.rmSync(path.join(dir, '.lorebin/cache'), {recursive: true, force: true})
    const child = call(...args)
    const outcome = child.status !== 0 ? 'blocked' : /Did you mean/.test(child.stderr) ? 'warned' : inspect() ?? 'missed'
    add(kind, id, valid, outcome)
  }
  const file = id => path.join(dir, '.lorebin/records', id, 'RECORD.md')
  const handEdit = (kind, id, valid, record, change) => {
    reset()
    const text = fs.readFileSync(file(record), 'utf8')
    const changed = change(text)
    assert.notEqual(changed, text)
    fs.writeFileSync(file(record), changed)
    call('sync')
    add(kind, id, valid, inspect() ?? 'missed')
  }
  const field = (key, value) => text => text.replace(/^(- TYPE: .*)$/m, `$1\n- ${key}: ${value}`)

  for (const from of types) {
    for (const to of types) {
      const [source, target] = from === to ? ids[from] : [ids[from][0], ids[to][0]]
      for (const verb of allVerbs) {
        const valid = verbs[from][to] === verb
        if (from === 'rule' && to === 'rule' && valid) continue
        const id = `${from}-${verb}-${to}`
        if (valid) attempt('valid-link', id, true, ['edit', source, '--link', target])
        else if (verb === 'requires' || verb === 'extends') attempt('link-command', id, false, ['edit', source, '--' + verb, target])
        if (!valid) handEdit('link-in-file', id, false, source, field(verb.toUpperCase(), target))
      }
      for (const [property, valid] of [
        ['contradicts', from === 'fact' && to === 'fact'],
        ['constraint', from === 'rule' && to === 'fact'],
        ['supersedes', from === to && from !== 'task']
      ]) {
        attempt(valid ? 'valid-property' : 'invalid-property', [from, property, to].join('-'), valid, ['edit', source, '--' + property, target])
      }
    }
  }
  for (const name of subjects) {
    for (const {kind, edit, changed} of misspell(name)) attempt('name-' + kind, `subject-${name}-${edit}`, false, ['add', 'New reading', '--type', 'note', '--subject', changed])
  }
  for (const name of conditions) {
    for (const {kind, edit, changed} of misspell(name)) attempt('name-' + kind, `context-${name}-${edit}`, false, ['add', 'New reading', '--type', 'note', '--context', changed + '=two'])
  }
  for (const name of subjects) attempt('name-no-index', 'subject-' + name, false, ['add', 'New reading', '--type', 'note', '--subject', misspell(name)[0].changed], false)
  for (const name of conditions) attempt('name-no-index', 'context-' + name, false, ['add', 'New reading', '--type', 'note', '--context', misspell(name)[0].changed + '=two'], false)
  for (const {kind, edit, changed} of misspell('verify')) attempt('name-' + kind, 'action-verify-' + edit, false, ['timeline', ids.fact[0], '--plan', changed, '--due', '2099-01-01'])
  for (const name of validSubjects) attempt('valid-name', 'subject-' + name, true, ['add', 'New reading', '--type', 'note', '--subject', name])
  for (const name of validConditions) attempt('valid-name', 'context-' + name, true, ['add', 'New reading', '--type', 'note', '--context', name + '=two'])
  for (const name of ['repeat', 'retest', 'notify']) attempt('valid-name', 'action-' + name, true, ['timeline', ids.fact[0], '--plan', name, '--due', '2099-01-01'])
  for (const [name, value] of Object.entries(fields)) {
    for (const {kind, edit, changed} of misspell(name)) handEdit('field-' + kind, `${name}-${edit}`, false, ids.fact[0], field(changed, value))
  }
  for (const name of customFields) handEdit('valid-field', name, true, ids.fact[0], field(name, 'high'))

  const rule = (title, data, ...rest) => ['add', title, '--type', 'rule', '--subject', 'report.page', '--data', JSON.stringify(data), '--rationale', 'Agreed', ...rest]
  for (const [valid, list] of [[false, shapes], [true, validShapes]]) {
    for (const {name, data, base: original = base} of list) {
      reset()
      const parent = read(...rule('Page', original)).id
      const child = call(...rule('Page for prints', data, '--context', 'use=print', '--extends', parent))
      add(valid ? 'valid-exception' : 'exception', name, valid, child.status !== 0 ? 'blocked' : inspect() ?? 'missed')
      reset()
      const again = read(...rule('Page', original)).id
      read(...rule('Page for prints', original, '--context', 'use=print', '--extends', again))
      const edit = call('edit', again, '--data', JSON.stringify(data))
      add(valid ? 'valid-exception' : 'changed-rule', 'main-' + name, valid, edit.status !== 0 ? 'blocked' : inspect() ?? 'missed')
    }
  }
  return rows
}

module.exports = {check, misspell}
