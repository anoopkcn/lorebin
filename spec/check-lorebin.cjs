const assert = require('node:assert/strict')
const test = require('node:test')
const { execFileSync, spawn } = require('node:child_process')
const { once } = require('node:events')
const { createInterface } = require('node:readline')
const { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } = require('node:fs')
const { tmpdir } = require('node:os')
const { join, resolve } = require('node:path')
const { applicability } = require('./examples.test.cjs')
const examples = require('./examples.json')

function project(t, owner = 'owner') {
  const bin = resolve(__dirname, '../zig-out/bin/lorebin')
  const cwd = mkdtempSync(join(tmpdir(), 'tmp-lorebin-'))
  let host
  t.after(async () => {
    if (host && host.exitCode === null && host.signalCode === null) {
      const exited = once(host, 'exit')
      host.kill()
      await exited
    }
    rmSync(cwd, { force: true, recursive: true })
  })
  const env = { PATH: process.env.PATH, HOME: join(cwd, 'home'), XDG_DATA_HOME: join(cwd, 'data'), LOREBIN_AGENT: owner }
  mkdirSync(env.HOME)
  const command = environment => (...args) => execFileSync(bin, args, { cwd, env: environment, encoding: 'utf8', stdio: 'pipe' }).trim()
  const run = command(env)
  const read = (...args) => JSON.parse(run(...args, '--json')).result
  async function worker(name) {
    const token = run('policy', '--grant', name, '--role', 'worker')
    const address = 'unix:host.sock'
    host = spawn(bin, ['serve', '--listen', address], { cwd, env })
    for await (const line of createInterface({ input: host.stderr })) {
      if (!line.includes('Serving')) continue
      mkdirSync(join(cwd, 'client'))
      const client = command({ ...env, LOREBIN_TOKEN: token, LOREBIN_AGENT: name })
      const remote = (...args) => client('--root', 'client', ...args)
      remote('project', '--join', address)
      return remote
    }
    assert.fail('The shared host stopped before accepting connections')
  }
  run('project', '--init')
  return { cwd, run, read, worker }
}

function conditions(context) {
  return Object.entries(context).flatMap(([key, value]) => ['--context', key + '=' + value])
}

test('Lorebin and the draft agree on all 729 two-key comparisons', t => {
  const { run, read } = project(t)
  const values = [null, 'a', 'b']
  const contexts = values.flatMap(site => values.map(os =>
    Object.fromEntries(Object.entries({ site, os }).filter(([, value]) => value !== null))))
  const notes = contexts.map((context, i) => run('add', 'Observation ' + i, '--type', 'note', ...conditions(context)))
  for (const [i, fact] of contexts.entries()) {
    const id = run('add', 'Statement ' + i, '--type', 'fact', ...conditions(fact))
    for (const note of notes) run('timeline', id, '--assess', 'contrary', '--note', note)
    for (const query of contexts) {
      const rows = read('timeline', id, ...conditions(query)).assessments
      assert.equal(rows.length, notes.length)
      for (const [j, row] of rows.entries()) {
        assert.equal(row.standing, 'current')
        assert.equal(row.note.split('@')[0], notes[j])
        assert.equal(row.applicability, applicability(fact, contexts[j], query), JSON.stringify({ fact, note: contexts[j], query }))
      }
    }
  }
})

for (const { name, initial, steps } of examples.histories) {
  test('Lorebin history: ' + name, t => {
    const { run, read } = project(t)
    const items = new Map()
    const reviews = new Map()
    function publish(id, type, ...args) {
      const record = run('add', 'Memory ' + id, '--type', type, '--subject', 'example.' + type, ...args)
      items.set(id, { record, type })
    }
    function standing(id) {
      if (reviews.has(id)) {
        const { fact, action } = reviews.get(id)
        return read('timeline', fact).assessments.find(row => row.id === action).standing
      }
      const { record, type } = items.get(id)
      const view = read('show', record)
      if (view.superseded_by?.length) return 'replaced'
      if (type === 'task') return view.workflow.result ?? 'open'
      return view.record.disposition ?? (type === 'rule' ? 'active' : 'current')
    }
    for (const [id, type] of Object.entries(initial)) publish(id, type)
    for (const { op, target, id, note, judgment, result, expect } of steps) {
      const item = items.get(target)
      if (op === 'assess') {
        const action = run('timeline', item.record, '--assess', judgment, '--note', items.get(note).record)
        reviews.set(id, { fact: item.record, action })
      } else if (op === 'withdraw' && reviews.has(target)) {
        const { fact, action } = reviews.get(target)
        run('timeline', fact, '--withdraw', '--assessment', action)
      } else if (op === 'withdraw' || op === 'hold') {
        run('timeline', item.record, '--' + op)
      } else if (op === 'supersede') {
        publish(id, item.type, '--supersedes', item.record)
      } else if (op === 'tag') {
        run('edit', item.record, '--add-tag', 'sample')
      } else if (op === 'revise') {
        run('edit', item.record, '--title', 'Revised ' + id)
      } else if (op === 'close') {
        run('finish', run('claim', item.record), '--result', result)
      } else assert.fail('Unsupported history step ' + op)
      for (const [key, value] of Object.entries(expect)) assert.equal(standing(key), value, op + ' ' + key)
    }
  })
}

for (const { name, base, local, steps } of examples.rules) {
  test('Lorebin rule: ' + name, { timeout: 15000 }, async t => {
    const { run, read, worker } = project(t, local.owner)
    const add = (title, ...args) => run('add', title, '--type', 'rule', '--subject', 'export.days', ...args)
    const general = add('Keep originals', '--data', '{"days":14}')
    const approval = read('timeline', general).statement
    const rule = add('Studio policy', '--context', 'site=studio', '--extends', general, '--data', '{"days":7}')
    if (base !== local.extends) {
      run('edit', general, '--data', '{"days":12}')
      run('edit', general, '--data', '{"days":14}')
    }
    const actions = new Map()
    const revisions = [read('timeline', rule).record_revision]
    let decision
    for (const step of steps) {
      assert.equal(step.target, local.id)
      const send = step.actor === local.owner ? run : await worker(step.actor)
      const args = ['timeline', rule, '--' + step.op]
      if (step.hold) args.push(actions.get(step.hold))
      if (step.fallback) {
        assert.ok(step.fallback === 'block' || step.fallback === local.extends)
        args.push('--fallback', step.fallback === 'block' ? 'block' : general + '@' + approval)
      }
      args.push('--revision', revisions[step.expected], '--json')
      const before = revisions.at(-1)
      let outcome = 'applied'
      try {
        decision = JSON.parse(send(...args)).result.id
        actions.set(step.id, decision)
      } catch (error) {
        if (!error.stderr) throw error
        const code = JSON.parse(error.stderr).error.code
        if (step.actor !== local.owner) assert.equal(code, 'RuleOwner')
        else assert.ok(['StaleRevision', 'ActionEnded'].includes(code), code)
        outcome = 'rejected'
      }
      const after = read('timeline', rule)
      if (outcome === 'applied') {
        assert.notEqual(after.record_revision, before)
        revisions.push(after.record_revision)
      } else assert.equal(after.record_revision, before)
      const choice = read('resolve', 'export.days', '--context', 'site=studio')
      const selection = choice.status !== 'resolved' ? choice.status : choice.ids.includes(rule) ? 'exception' : 'base'
      if (selection === 'base') {
        assert.deepEqual(choice.ids, [general])
        assert.equal(choice.fallbacks[0].approval, approval)
        assert.equal(choice.fallbacks[0].action, decision)
      }
      if (choice.status !== 'resolved') assert.equal(choice.data, null)
      assert.deepEqual([outcome, after.disposition ?? 'active', revisions.length - 1, selection], step.expect)
    }
  })
}

test('Lorebin distinguishes closure triggers from task prerequisites', t => {
  const { cwd, run, read } = project(t)
  for (const row of examples.tasks) {
    const work = run('add', 'Obtain authorization')
    const child = run('add', 'Clean up exports', '--requires', work)
    const watch = run('add', 'Monitor authorization', '--type', 'note')
    const plan = run('timeline', watch, '--plan', 'notify', '--closed', work)
    for (const result of row.history) {
      if (result === 'reopen') run('reopen', work)
      else if (result === 'unknown') {
        const file = join(cwd, '.lorebin', 'records', work, 'RECORD.md')
        const action = {
          id: 'import-' + work, action: 'close', statement: read('timeline', work).statement,
          created: { at: new Date().toISOString(), actor: 'import' },
          data: { result, reason: 'The original closure time and outcome are unknown.' }
        }
        const text = readFileSync(file, 'utf8').replace('- STATUS: OPEN', '- STATUS: CLOSED')
        writeFileSync(file, text.replace(/^- ACTION: .+$/m, line => line + '\n- ACTION: ' + JSON.stringify(action)))
        run('sync')
        assert.equal(read('show', work).workflow.result, result)
      } else run('finish', run('claim', work), '--result', result)
    }
    const notices = read('list', '--needs-me').records
    assert.equal(notices.some(item => item.action_id === plan && item.ready), row.closed)
    assert.equal(read('show', child, '--handoff').unresolved.length === 0, row.satisfied)
  }
})
