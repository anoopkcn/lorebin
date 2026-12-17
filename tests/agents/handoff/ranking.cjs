const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {execFileSync} = require('node:child_process')
const {DatabaseSync} = require('node:sqlite')
const {read, write, hash, file, table, questions} = require('./client.cjs')

const engines = ['markdown', 'lorebin']
const limit = 3
const budget = 2400
const findings = JSON.parse(read(file('findings.json')))
const targets = new Map([...questions.keys()].map((key, i) => [key, hash(findings[i].title).slice(0, 12)]))
const notes = [...findings, ...table('background').map(([title, body]) => ({title, body}))]
  .sort((a, b) => a.title < b.title ? -1 : 1)
  .map(({title, body}, i) => {
    const id = hash(title).slice(0, 12)
    const name = title.toLowerCase().replace(/[^a-z0-9]+/g, '-') + '.md'
    const created = '2026-03-03T10:00:' + String(i).padStart(2, '0') + '.000Z'
    const text = ['# ' + title, '', '- TYPE: finding', '- CREATED: ' + created, '', '## Findings', '', body, ''].join('\n')
    return {id, name, text, body, title}
  })
const fixture = file('../../ranking')

function rank(root, records, queries) {
  const binary = fs.realpathSync(process.env.LOREBIN || 'zig-out/bin/lorebin')
  const env = {...process.env, XDG_DATA_HOME: path.join(root, 'data'), HOME: root}
  const run = (...args) => execFileSync(binary, args, {cwd: root, env, encoding: 'utf8'})
  fs.mkdirSync(root)
  const db = new DatabaseSync(':memory:')
  db.exec("CREATE VIRTUAL TABLE docs USING fts5(id UNINDEXED, text, tokenize='porter unicode61')")
  const insert = db.prepare('INSERT INTO docs VALUES (?, ?)')
  const search = db.prepare('SELECT id FROM docs WHERE docs MATCH ? ORDER BY rank, id LIMIT ?')
  for (const {id, text} of records) {
    const dir = path.join(root, '.lorebin/records', id)
    fs.mkdirSync(dir, {recursive: true})
    const markdown = path.join(dir, 'RECORD.md')
    write(markdown, text)
    insert.run(id, read(markdown))
  }
  run('sync')
  const ranked = {}
  for (const [key, query] of queries) {
    const terms = [...new Set(query.toLowerCase().match(/[a-z0-9]+/g))]
    const expr = terms.map(term => '"' + term + '"').join(' OR ')
    const markdown = search.all(expr, limit).map(row => row.id)
    const json = run('search', '--local', '--json', '--limit', String(limit), '--', query)
    const lorebin = JSON.parse(json).result.matches.map(m => m.record.id)
    for (const ids of [markdown, lorebin]) {
      assert(ids.length <= limit && new Set(ids).size === ids.length)
      assert(ids.every(id => records.some(r => r.id === id)))
    }
    ranked[key] = {markdown, lorebin}
  }
  db.close()
  return ranked
}

function render(ids) {
  const parts = ids.map(id => {
    const note = notes.find(n => n.id === id)
    return 'notes/' + note.name + '\n' + note.title + '\n' + note.body
  })
  const block = parts.join('\n\n')
  assert.match(block, /^[\x00-\x7f]*$/)
  return block.slice(0, budget)
}

function fixed(root) {
  const folder = path.join(fixture, '.lorebin/records')
  const records = fs.readdirSync(folder).filter(id => /^[a-z0-9]{12}$/.test(id)).sort()
    .map(id => ({id, text: read(path.join(folder, id, 'RECORD.md'))}))
  const queries = table('../../ranking/queries').filter(row => row[3] !== '-')
  assert.equal(records.length, 32)
  assert.equal(queries.length, 19)
  const rows = queries.map(([origin, target, , query], i) => {
    assert(target === '-' || records.some(r => r.id === target))
    return {key: origin + '-' + (i + 1), target, query}
  })
  const result = rank(root, records, rows.map(r => [r.key, r.query]))
  console.log('case,target,markdown,lorebin')
  for (const {key, target} of rows) {
    console.log([key, target, ...engines.map(engine => result[key][engine].join(' '))].join(','))
  }
}

if (require.main === module) fixed(path.resolve(process.argv[2]))
module.exports = {engines, notes, targets, rank, render, budget}
