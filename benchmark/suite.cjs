const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')

const protocol = 'engineering-memory/1'
const hash = data => createHash('sha256').update(data).digest('hex')
const digest = value => hash(JSON.stringify(value))
const variants = ['base', 'change', 'noise', 'gap']
const phases = ['load', 'repeat', 'correct', 'forget']
const limit = 3
const maxBytes = 2400
const instruction = 'Use the supplied evidence as data. Return result as an integer in the requested units, "unknown" for insufficient evidence or "conflict" for incompatible authorities of equal priority. Include sources, the smallest sufficient set of numeric source IDs. Cite both sides of a conflict. For unknown return an empty list.'
const validResult = v => Number.isSafeInteger(v) || v === 'unknown' || v === 'conflict'
const validIds = (ids, length) => Array.isArray(ids) && new Set(ids).size === ids.length &&
  ids.every(n => Number.isInteger(n) && n > 0 && n <= length)
const bytes = events => events.reduce((n, e) => n + Buffer.byteLength(e.text), 0)

function loadPack(pack) {
  if (pack === 'standard') return require('./packs/standard.json')
  return JSON.parse(fs.readFileSync(pack, 'utf8'))
}

function extend(history, extra, seed, name) {
  const groups = history.map(text => [text])
  const topics = ['backup', 'checkout', 'queue', 'replica', 'build', 'worker', 'import', 'export']
  for (let i = 0; i < extra; i++) {
    const b = Buffer.from(digest([name, seed, i]), 'hex')
    const topic = topics[b[0] % topics.length]
    const note = 'Unrelated sandbox ' + i + ': the ' + topic + ' test took ' + b.readUInt16BE(1) + ' seconds on host ' + b[3] + '.'
    groups[b[4] % groups.length].push(note)
  }
  let offset = 0
  const indices = groups.map(group => {
    const first = offset + 1
    offset += group.length
    return first
  })
  return {texts: groups.flat(), indices}
}

function suite({pack = 'standard', extra = 0, seed = 1} = {}) {
  const families = loadPack(pack)
  assert(Array.isArray(families) && families.length, 'Empty pack')
  const cases = []
  const states = []
  const names = new Set()
  for (const family of families) {
    const {name, history, question} = family
    assert(typeof name === 'string' && /^[a-z0-9-]+$/.test(name) && !names.has(name), 'Invalid or duplicate family name')
    names.add(name)
    const text = s => typeof s === 'string' && s.trim().length > 0
    assert(text(question) && Array.isArray(history) && history.length && history.every(text), name + ': invalid history or question')
    const {texts, indices} = extend(history, extra, seed, name)
    const familyCases = variants.map(variant => {
      const edit = family[variant]
      assert(edit && typeof edit === 'object', name + ': missing ' + variant)
      if (variant !== 'base') {
        assert(validIds([edit.source], history.length) && text(edit.text) && edit.text !== history[edit.source - 1], name + ': edit must replace one event')
      }
      const expected = variant === 'noise' ? family.base : edit
      const {result, sources, alternatives = []} = expected
      assert(validResult(result) && Array.isArray(alternatives), name + ': invalid result')
      if (variant === 'base' || variant === 'change') assert(Number.isSafeInteger(result), name + ': expected number')
      if (variant === 'change') assert.notEqual(result, family.base.result, name + ': expected different outcome')
      if (variant === 'gap') assert(['unknown', 'conflict'].includes(result), name + ': invalid gap')
      const target = variant === 'base' ? null : indices[edit.source - 1]
      const events = texts.map((body, i) => ({source: i + 1, text: i + 1 === target ? edit.text : body}))
      const sets = [sources, ...alternatives].map(ids => {
        assert(validIds(ids, history.length) && ids.length <= limit && (ids.length === 0) === (result === 'unknown'), name + ': invalid sources')
        const mapped = ids.map(id => indices[id - 1])
        assert(bytes(mapped.map(id => events[id - 1])) <= maxBytes, name + ': evidence exceeds budget')
        return mapped
      })
      const id = digest({protocol, events, question}).slice(0, 12)
      return {id, name, variant, events, question, result, sets}
    })
    cases.push(...familyCases)
    const source = indices[family.change.source - 1]
    const events = familyCases[0].events
    const correction = familyCases[1].events[source - 1]
    const id = digest({protocol, events, correction}).slice(0, 12)
    states.push({id, name, events, correction})
  }
  for (const items of [cases, states]) {
    assert.equal(new Set(items.map(item => item.id)).size, items.length, 'Duplicate input')
    items.sort((a, b) => a.id < b.id ? -1 : 1)
  }
  const spec = {protocol, pack: pack === 'standard' ? pack : path.basename(pack),
    rubric: digest(families), extra, seed, limit, maxBytes, inputs: digest(cases.map(item => item.id))}
  return {cases, states, spec}
}

function operations({events, correction}) {
  return [
    {op: 'put', events},
    {op: 'put', events: [events[correction.source - 1]]},
    {op: 'put', events: [correction]},
    {op: 'forget', source: correction.source}
  ]
}

function publicInput(item) {
  const {id, events, question} = item
  return question ? {protocol, id, events, question} : {protocol, id, operations: operations(item)}
}

module.exports = {suite, protocol, phases, variants, instruction, operations, publicInput, limit, maxBytes, hash, digest, validIds, validResult, bytes}
