const assert = require('node:assert/strict')
const test = require('node:test')
const examples = require('./examples.json')

function applicability(fact, note, query) {
  const keys = new Set([...Object.keys(fact), ...Object.keys(query)])
  let missing = keys.size === 0
  for (const key of keys) {
    const values = [fact, query, note].filter(x => Object.hasOwn(x, key)).map(x => x[key])
    if (new Set(values).size > 1) return 'elsewhere'
    if (!Object.hasOwn(note, key)) missing = true
  }
  return missing ? 'unknown' : 'here'
}

function changeApproval(rule, change) {
  const { op, id, hold, fallback } = change
  if (rule.state === 'withdrawn') return false
  if (op === 'release') {
    if (rule.state !== 'paused' || hold !== rule.hold || Object.hasOwn(change, 'fallback')) return false
    rule.state = 'active'
  } else {
    if (Object.hasOwn(change, 'fallback') && !['block', rule.extends].includes(fallback)) return false
    if (op === 'withdraw') rule.state = 'withdrawn'
    else if (op === 'hold' && id && rule.state === 'active') rule.state = 'paused'
    else return false
  }
  rule.hold = op === 'hold' ? id : undefined
  rule.fallback = fallback
  return true
}

function history(initial) {
  const items = new Map()
  const ids = new Set()
  function publish(id, type) {
    assert.ok(id && !ids.has(id))
    ids.add(id)
    const item = { type, statement: id, state: type === 'task' ? 'open' : type === 'rule' ? 'active' : 'current' }
    items.set(id, item)
    return item
  }
  for (const [id, type] of Object.entries(initial)) publish(id, type)

  function read(id) {
    const item = items.get(id)
    assert.ok(item, id)
    if (item.successor && item.state !== 'withdrawn') return 'replaced'
    if (item.type === 'assessment' && item.state === 'current') {
      for (const [endpoint, statement] of item.references) {
        if (read(endpoint) !== 'current' || items.get(endpoint).statement !== statement) return 'historical'
      }
    }
    return item.state
  }

  function apply(change) {
    const { op, target, id, note, judgment, result } = change
    const item = items.get(target)
    assert.ok(item, target)
    if (op === 'assess') {
      assert.equal(item.type, 'fact')
      assert.equal(items.get(note)?.type, 'note')
      assert.equal(read(target), 'current')
      assert.equal(read(note), 'current')
      assert.ok(['consistent', 'contrary', 'inconclusive'].includes(judgment))
      const references = [target, note].map(key => [key, items.get(key).statement])
      Object.assign(publish(id, 'assessment'), { references, judgment })
    } else if (op === 'revise' || op === 'tag') {
      assert.equal(read(target), 'current')
      assert.ok(['note', 'fact'].includes(item.type))
      if (op === 'revise') {
        assert.ok(id && !ids.has(id))
        ids.add(id)
        item.statement = id
      }
    } else if (op === 'supersede') {
      assert.ok(['note', 'fact', 'rule'].includes(item.type))
      assert.equal(item.successor, undefined)
      publish(id, item.type)
      item.successor = id
    } else if (op === 'close' || op === 'reopen') {
      assert.equal(item.type, 'task')
      if (op === 'close') {
        assert.equal(item.state, 'open')
        assert.ok(['completed', 'cancelled', 'unknown'].includes(result))
        item.state = result
      } else {
        assert.notEqual(item.state, 'open')
        item.state = 'open'
      }
    } else {
      assert.equal(item.successor, undefined)
      assert.notEqual(item.state, 'withdrawn')
      if (item.type === 'rule') {
        if (id) assert.ok(!ids.has(id))
        assert.ok(changeApproval(item, change))
        if (id) ids.add(id)
      } else {
        assert.equal(op, 'withdraw')
        assert.notEqual(item.type, 'task')
        item.state = 'withdrawn'
      }
    }
  }

  return { apply, read }
}

function ruleTrace(base, local, steps) {
  const ids = new Set()
  const rule = { ...local, state: 'active' }

  function observe(outcome) {
    const { state, fallback } = rule
    let choice = 'review'
    if (fallback === 'block') choice = 'blocked'
    else if (base === local.extends) {
      if (state === 'active') choice = 'exception'
      else if (fallback === base) choice = 'base'
    }
    return [outcome, state, ids.size, choice]
  }

  const rows = [observe('initial')]
  for (const change of steps) {
    const { id, target, actor, expected } = change
    if (!id || ids.has(id) || expected !== ids.size || actor !== local.owner ||
        target !== local.id || !changeApproval(rule, change)) {
      rows.push(observe('rejected'))
      continue
    }
    ids.add(id)
    rows.push(observe('applied'))
  }
  return rows
}

for (const { name, initial, steps } of examples.histories) {
  test(name, () => {
    const view = history(initial)
    for (const { expect, ...step } of steps) {
      view.apply(step)
      for (const [id, value] of Object.entries(expect)) assert.equal(view.read(id), value, id)
    }
  })
}

test('A known mismatch takes priority over missing conditions', () => {
  for (const { fact, note, query, expect } of examples.applicability) {
    assert.equal(applicability(fact, note, query), expect)
  }
})

for (const { name, base, local, steps } of examples.rules) {
  test(name, () => {
    const rows = ruleTrace(base, local, steps)
    assert.deepEqual(rows.slice(1), steps.map(s => s.expect))
  })
}

test('Ending a task and satisfying a prerequisite are separate answers', () => {
  for (const row of examples.tasks) {
    const view = history({ T: 'task' })
    for (const result of row.history) {
      view.apply({ op: result === 'reopen' ? 'reopen' : 'close', target: 'T', result })
    }
    assert.equal(view.read('T') !== 'open', row.closed)
    assert.equal(view.read('T') === 'completed', row.satisfied)
  }
})

module.exports = { applicability, history, ruleTrace }
