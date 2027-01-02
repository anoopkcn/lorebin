const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {extractProject, writeProject} = require('./cases.cjs')
const {bm25} = require('./methods.cjs')
const {session} = require('./structured.cjs')
const cases = require('../cases/trace.json')

const depth = 5
function variants(question) {
  const common = ['clean', 'missing', 'wrong']
  return question.kind === 'current' ? common : [...common, 'cited', 'misleading']
}

function linksFor({drop, wrong}, variant, records = cases.records) {
  const links = records.flatMap(record => record.links.map(link => [record.key, ...link]))
  if (variant === 'wrong') return [...links, wrong]
  if (variant === 'clean') return links
  const missing = links.filter(([source, , target]) => source !== drop[0] || target !== drop[1])
  if (variant === 'missing') return missing
  if (variant === 'misleading') return [...missing, wrong]
  assert.equal(variant, 'cited')
  const [source, verb, target] = links.find(([from, , to]) => from === drop[0] && to === drop[1])
  assert(['assumes', 'based-on', 'implements', 'requires', 'supports', 'guides'].includes(verb), verb)
  const citation = ['supports', 'guides'].includes(verb) ? [target, 'source', source] : [source, 'source', target]
  return [...missing, citation]
}

function readLinks(dir) {
  const base = path.join(dir, '.lorebin/records')
  const known = new Set(fs.readdirSync(base))
  const names = /^- (?:REQUIRES|SOURCE|EXTENDS|BASED-ON|SUPPORTS|INFORMS|PRODUCES|DERIVED-FROM|MANDATES|ASSUMES|GOVERNS|IMPLEMENTS|TESTS|GUIDES|EXPLAINS|ASSESSES|PROMPTS|QUALIFIES|REVISITS): (.*)$/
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

function lorebinTrace(read, start, kind, focused, legacy = false) {
  if (kind === 'current') {
    const replacements = read('show', start).superseded_by
    return replacements?.length ? replacements : [start]
  }
  const command = legacy ? ['show', start, '--trace'] : ['tree', start]
  if (focused) command.push('--follow', kind === 'why' ? 'reasons' : 'effects')
  const {matches, omitted} = read(...command, '--depth', String(depth), '--limit', '200')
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
  for (const [name, binary, focused, legacy] of binaries) {
    const {read} = session(binary, dir, path.join(home, name))
    const [match] = read('recall', '--local', '--limit', '1', question).matches
    for (const method of focused ? [name, focused] : [name]) {
      const run = id => lorebinTrace(read, id, kind, method === focused, legacy)
      const given = run(start)
      const found = !match ? [] : match.record.id === start ? given : run(match.record.id)
      answers.push([method, 'given', given], [method, 'question', found])
    }
  }
  return answers.map(([method, wording, records]) => ({
    area: 'trace', id: `trace-${item.id}-${item.variant}`, set: item.set, split: item.split, variant: item.variant, kind, method, wording, records, ...grade(item, records)
  }))
}

function writeVariant(dir, records, question, variant) {
  const links = linksFor(question, variant, records)
  const ids = writeProject(dir, records.map(record => ({...record, links: links.filter(([source]) => source === record.key).map(([, ...link]) => link)})))
  const key = name => {
    assert(ids.has(name), 'Unknown memory: ' + name)
    return ids.get(name)
  }
  return {...question, variant, set: 'invented', start: key(question.start), needs: question.needs.map(key), optional: question.optional?.map(key)}
}

function trace(builds, withTemp) {
  const binaries = builds.map(([name, binary]) => {
    const help = execFileSync(binary, ['--help', '--all'], {encoding: 'utf8'})
    const legacy = name === 'previous' && !/^  tree /m.test(help)
    const focused = help.includes('--follow') && (name === 'lorebin' ? 'focused' : 'previous-focused')
    return [name, binary, focused, legacy]
  })
  const rows = cases.questions.flatMap(question => variants(question).flatMap(variant => withTemp(home => {
    const dir = path.join(home, 'project')
    const item = writeVariant(dir, cases.records, question, variant)
    return answer(item, binaries, dir, home)
  })))
  return [...rows, ...withTemp(home => {
    const dir = path.join(home, 'project')
    extractProject(dir)
    return cases.project.flatMap(item => answer({...item, variant: 'pinned', set: 'project'}, binaries, dir, home))
  })]
}

module.exports = {cases, linksFor, followLinks, lorebinTrace, grade, writeVariant, trace}
