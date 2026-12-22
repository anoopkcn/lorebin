const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')

const limit = 3
const maxBytes = 2400
const size = text => Buffer.byteLength(text)
const words = text => text.toLowerCase().match(/[\p{L}\p{N}]+/gu) || []

function environment(home) {
  const env = {PATH: process.env.PATH, HOME: home, USERPROFILE: home, XDG_DATA_HOME: path.join(home, 'data'),
    TMPDIR: home, LANG: 'C', GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null'}
  if (process.env.SystemRoot) env.SystemRoot = process.env.SystemRoot
  return env
}

function lorebin(binary) {
  return (dir, home) => {
    const options = {cwd: dir, env: environment(home), encoding: 'utf8', maxBuffer: 1 << 26, stdio: ['ignore', 'pipe', 'pipe']}
    execFileSync(binary, ['--root', dir, 'sync'], options)
    return question => {
      const args = ['--root', dir, 'recall', '--local', '--limit', String(limit), '--max-bytes', String(maxBytes)]
      const {matches} = JSON.parse(execFileSync(binary, [...args, '--json', '--', question], options)).result
      return matches.map(({record, passages}) => ({
        id: record.id, title: record.title, passages: passages.map(passage => passage.text)
      }))
    }
  }
}

function readRecords(dir) {
  const base = path.join(dir, '.lorebin/records')
  return fs.readdirSync(base).sort().map(id => {
    const lines = fs.readFileSync(path.join(base, id, 'RECORD.md'), 'utf8').split('\n')
    const title = lines[0].replace(/^# /, '')
    let end = 1
    while (end < lines.length && (lines[end] === '' || /^- [A-Z-]+: /.test(lines[end]))) end++
    const fields = lines.slice(1, end).filter(line => line && !line.startsWith('- ACTION:')).join('\n')
    const passages = lines.slice(end).join('\n').split(/\n\s*\n/).map(text => text.trim()).filter(text => text && !/^#+ [^\n]*$/.test(text))
    return {id, title, fields, passages}
  })
}

function pack(ranked, rankPassages) {
  const results = ranked.slice(0, limit).map(({id, title, passages}) => ({id, title, passages: [], waiting: rankPassages(passages)}))
  let left = maxBytes
  for (let added = true; added;) {
    added = false
    for (const result of results) {
      const index = result.waiting.findIndex(text => size(text) <= left)
      if (index < 0) continue
      const [text] = result.waiting.splice(index, 1)
      result.passages.push(text)
      left -= size(text)
      added = true
    }
  }
  return results.map(({id, title, passages}) => ({id, title, passages}))
}

function overlap(dir) {
  const records = readRecords(dir)
  return question => {
    const query = new Set(words(question))
    const score = text => new Set(words(text).filter(word => query.has(word))).size
    const order = (items, read) => items.map((item, i) => ({item, i, score: score(read(item))}))
      .filter(entry => entry.score > 0).sort((a, b) => b.score - a.score || a.i - b.i).map(entry => entry.item)
    const ranked = order(records, record => [record.title, record.fields, ...record.passages].join('\n'))
    return pack(ranked, passages => order(passages, text => text))
  }
}

function bm25(dir) {
  const {DatabaseSync} = require('node:sqlite')
  const records = readRecords(dir)
  const db = new DatabaseSync(':memory:')
  db.exec("CREATE VIRTUAL TABLE records USING fts5(title, body, tokenize='porter unicode61')")
  db.exec("CREATE VIRTUAL TABLE passages USING fts5(record UNINDEXED, body, tokenize='porter unicode61')")
  const addRecord = db.prepare('INSERT INTO records(rowid, title, body) VALUES (?, ?, ?)')
  const addPassage = db.prepare('INSERT INTO passages(record, body) VALUES (?, ?)')
  db.exec('BEGIN')
  records.forEach(({title, fields, passages}, i) => {
    addRecord.run(i + 1, title, [fields, ...passages].join('\n\n'))
    for (const text of passages) addPassage.run(i + 1, text)
  })
  db.exec('COMMIT')
  const findRecords = db.prepare('SELECT rowid AS id FROM records WHERE records MATCH ? ORDER BY bm25(records), rowid LIMIT ?')
  const findPassages = db.prepare('SELECT body FROM passages WHERE passages MATCH ? AND record = ? ORDER BY bm25(passages), rowid')
  const rank = (question, count) => {
    const match = [...new Set(words(question))].map(word => `"${word}"`).join(' OR ')
    return {match, ranked: findRecords.all(match, count).map(({id}) => ({...records[id - 1], key: id}))}
  }
  const search = question => {
    const {match, ranked} = rank(question, limit)
    const results = ranked.map(record => ({...record, passages: findPassages.all(match, record.key).map(row => row.body)}))
    return pack(results, passages => [...passages])
  }
  search.ids = (question, count) => rank(question, count).ranked.map(record => record.id)
  return search
}

function gitLog(dir, home) {
  const repo = path.join(home, 'history')
  const options = {env: environment(home), encoding: 'utf8', maxBuffer: 1 << 26}
  const git = (args, input) => execFileSync('git', args, {...options, input})
  git(['init', '--quiet', '--bare', repo])
  const commits = readRecords(dir).map(({id, passages}, i) => {
    const text = passages.join('\n\n')
    return `commit refs/heads/notes\ncommitter Tester <${id}@example.invalid> ${1600000000 + i} +0000\ndata ${size(text)}\n${text}\n\n`
  })
  git(['--git-dir', repo, 'fast-import', '--quiet'], commits.join(''))
  const common = new Set('a an the and or of on in at to for from by with is are was were how what which who why when many did do does should may must can we it'.split(' '))
  return question => {
    const terms = words(question).filter(word => !common.has(word))
    if (!terms.length) return []
    const pattern = `(^|[^[:alnum:]])(${terms.join('|')})([^[:alnum:]]|$)`
    const fields = git(['--git-dir', repo, 'log', 'refs/heads/notes', '-i', '-E', '--grep=' + pattern,
      '-n', String(limit), '-z', '--format=%ce%x00%B']).split('\0')
    const ranked = []
    for (let i = 0; i + 1 < fields.length; i += 2) {
      ranked.push({id: fields[i].split('@')[0], title: '', passages: [fields[i + 1].trim()]})
    }
    return pack(ranked, passages => [...passages])
  }
}

function checkResults(results) {
  assert(results.length <= limit, 'Too many records')
  assert.equal(new Set(results.map(result => result.id)).size, results.length, 'Repeated record')
  const used = results.reduce((n, result) => n + result.passages.reduce((m, text) => m + size(text), 0), 0)
  assert(used <= maxBytes, 'Passages exceed the byte budget')
  return used
}

module.exports = {limit, maxBytes, environment, lorebin, overlap, bm25, gitLog, checkResults}
