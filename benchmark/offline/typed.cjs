const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {writeRecord} = require('./cases.cjs')
const {bm25} = require('./methods.cjs')
const {session} = require('./structured.cjs')

const folder = path.join(__dirname, '../cases/typed')
const limit = 3
const most = 6
const projects = fs.readdirSync(folder).sort().map(file => ({name: path.basename(file, '.json'), ...JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8'))}))
const field = verb => verb === 'requires' ? 'DEPENDS-ON' : verb.toUpperCase()

function writeProject(dir, records, linked) {
  const ids = new Map(records.map(({key}, i) => [key, String(i + 1).padStart(12, '0')]))
  records.forEach(({key, type, title, text, links}, i) => {
    const fields = linked ? links.map(([verb, target]) => {
      assert(ids.has(target), 'Unknown memory: ' + target)
      return `${field(verb)}: ${ids.get(target)}`
    }) : []
    if (type === 'task') fields.unshift('STATUS: OPEN')
    writeRecord(dir, {id: ids.get(key), type, title, text, fields}, i * 600)
  })
  return ids
}

function gradeAnswer(needs, optional, records) {
  const returned = records.filter(id => !optional.includes(id))
  const hits = needs.filter(id => returned.includes(id)).length
  return {hits, needed: needs.length, returned: returned.length, grade: needs.length ? {complete: hits === needs.length} : {quiet: returned.length === 0}}
}

function typed(binaries, withTemp) {
  return projects.flatMap(({name, split, records, questions}) => withTemp(home => {
    const dir = path.join(home, 'project')
    const bare = path.join(home, 'bare')
    const ids = writeProject(dir, records, true)
    writeProject(bare, records, false)
    const search = bm25(dir)
    const answers = [['bm25-six', question => search.ids(question, most)]]
    for (const [method, binary] of binaries) {
      const {read} = session(binary, dir, path.join(home, method))
      read('sync')
      answers.push([method, question => {
        const {matches, linked = []} = read('recall', '--local', '--limit', String(limit), question)
        return [...matches, ...linked].map(match => match.record.id)
      }])
      if (method !== 'lorebin') continue
      const plain = session(binary, bare, path.join(home, 'unlinked')).read
      plain('sync')
      answers.push(['unlinked-six', question => plain('recall', '--local', '--limit', String(most), question).matches.map(match => match.record.id)])
    }
    return questions.flatMap((item, i) => answers.map(([method, ask]) => {
      const answer = ask(item.question)
      assert(answer.length <= most, 'Too many records')
      return {area: 'typed', id: `typed-${name}-${String(i + 1).padStart(2, '0')}`, set: name, split, kind: item.kind, method, records: answer,
        ...gradeAnswer(item.needs.map(key => ids.get(key)), (item.optional ?? []).map(key => ids.get(key)), answer)}
    }))
  }))
}

module.exports = {projects, gradeAnswer, writeProject, typed}
