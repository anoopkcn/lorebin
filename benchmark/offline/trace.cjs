const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {extractProject, writeRecord} = require('./cases.cjs')
const {bm25} = require('./methods.cjs')
const {session} = require('./structured.cjs')
const cases = require('../cases/trace.json')

const depth = 5
const variants = ['clean', 'missing', 'wrong']
const ids = new Map(cases.records.map((record, i) => [record.key, String(i + 1).padStart(12, '0')]))
const idOf = key => {
  assert(ids.has(key), 'Unknown memory: ' + key)
  return ids.get(key)
}
const field = verb => verb === 'requires' ? 'DEPENDS-ON' : verb.toUpperCase()

function linksFor({drop, wrong}, variant) {
  const links = cases.records.flatMap(record => record.links.map(([verb, target]) => [record.key, verb, target]))
  if (variant === 'wrong') return [...links, wrong]
  if (variant === 'clean') return links
  const kept = links.filter(([source, , target]) => source !== drop[0] || target !== drop[1])
  assert.equal(kept.length, links.length - 1, 'The dropped link must exist once')
  return kept
}

function writeHistory(dir, links) {
  cases.records.forEach(({key, type, title, text}, i) => {
    const fields = links.filter(([source]) => source === key).map(([, verb, target]) => `${field(verb)}: ${idOf(target)}`)
    if (type === 'task') fields.unshift('STATUS: OPEN')
    writeRecord(dir, {id: idOf(key), type, title, text, fields}, i)
  })
}

function readLinks(dir) {
  const base = path.join(dir, '.lorebin/records')
  const known = new Set(fs.readdirSync(base))
  const names = /^- (?:DEPENDS-ON|SOURCE|SUPERSEDES|EXTENDS|BASED-ON|CONSTRAINED-BY|CONTRADICTS|SUPPORTS|INFORMS|PRODUCES|DERIVED-FROM|MANDATES|ASSUMES|GOVERNS|IMPLEMENTS|TESTS|GUIDES|EXPLAINS|ASSESSES|PROMPTS|QUALIFIES|REVISITS): (.*)$/
  return [...known].flatMap(source => {
    const header = fs.readFileSync(path.join(base, source, 'RECORD.md'), 'utf8').split('\n').slice(1)
    const end = header.findIndex(line => line && !/^- [A-Z-]+: /.test(line))
    return header.slice(0, end < 0 ? undefined : end).flatMap(line => [...(line.match(names)?.[1] ?? '').matchAll(/\b[0-9a-z]{12}\b/g)])
      .map(([target]) => [source, target]).filter(([, target]) => known.has(target))
  })
}

function followLinks(links, start, kind) {
  const seen = new Map([[start, 0]])
  for (const [id, level] of seen) {
    if (level === depth) continue
    for (const [source, target] of links) {
      const [from, to] = kind === 'why' ? [source, target] : [target, source]
      if (from === id && !seen.has(to)) seen.set(to, level + 1)
    }
  }
  return [...seen.keys()]
}

function lorebinTrace(read, start, kind) {
  if (kind === 'current') {
    const replacements = read('show', start).superseded_by
    return replacements?.length ? replacements : [start]
  }
  const {matches, omitted} = read('show', start, kind === 'why' ? '--explain' : '--impact', '--depth', String(depth), '--limit', '200')
  assert.equal(omitted, 0)
  return matches.map(match => match.record.id)
}

function grade({start, needs, optional = []}, results) {
  const returned = [...new Set(results)].filter(id => id !== start && !optional.includes(id))
  const hits = needs.filter(id => returned.includes(id)).length
  return {hits, needed: needs.length, returned: returned.length,
    grade: {complete: hits === needs.length, exact: hits === needs.length && returned.length === hits}}
}

function answer(item, binaries, dir, home) {
  const {question, start, kind, needs} = item
  const links = readLinks(dir)
  const search = bm25(dir)
  const title = fs.readFileSync(path.join(dir, '.lorebin/records', start, 'RECORD.md'), 'utf8').split('\n')[0].slice(2)
  const words = (text, count, skip) => search.ids(text, count + 1).filter(id => id !== skip).slice(0, count)
  const [first] = search.ids(question, 1)
  const answers = [
    ...[['bm25', needs.length], ['bm25-ten', 10]].flatMap(([name, count]) =>
      [[name, 'given', words(question + ' ' + title, count, start)], [name, 'question', words(question, count, start)]]),
    ['links', 'given', followLinks(links, start, kind)], ['links', 'question', followLinks(links, first, kind)]
  ]
  for (const [name, binary] of binaries) {
    const {read} = session(binary, dir, path.join(home, name))
    const [match] = read('recall', '--local', '--limit', '1', question).matches
    answers.push([name, 'given', lorebinTrace(read, start, kind)], [name, 'question', match ? lorebinTrace(read, match.record.id, kind) : []])
  }
  return answers.map(([method, wording, records]) => ({
    area: 'trace', id: `trace-${item.id}-${item.variant}`, set: item.set, split: item.split, variant: item.variant, kind, method, wording, records, ...grade(item, records)
  }))
}

function trace(binaries, withTemp) {
  const rows = cases.questions.flatMap(question => variants.flatMap(variant => withTemp(home => {
    const dir = path.join(home, 'project')
    writeHistory(dir, linksFor(question, variant))
    const item = {...question, variant, set: 'invented', start: idOf(question.start), needs: question.needs.map(idOf), optional: question.optional?.map(idOf)}
    return answer(item, binaries, dir, home)
  })))
  return [...rows, ...withTemp(home => {
    const dir = path.join(home, 'project')
    extractProject(dir)
    return cases.project.flatMap(item => answer({...item, variant: 'pinned', set: 'project'}, binaries, dir, home))
  })]
}

module.exports = {cases, variants, linksFor, writeHistory, readLinks, followLinks, grade, trace}
