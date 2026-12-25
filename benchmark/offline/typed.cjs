const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {writeProject, extractProject, project, projectCases} = require('./cases.cjs')
const {limit, bm25} = require('./methods.cjs')
const {session} = require('./structured.cjs')
const {grade} = require('./trace.cjs')

const folder = path.join(__dirname, '../cases/typed')
const most = 6
const projects = fs.readdirSync(folder).sort().map(file => ({name: path.basename(file, '.json'), ...JSON.parse(fs.readFileSync(path.join(folder, file), 'utf8'))}))

function expandedIds({matches, linked = [], leads = []}) {
  assert.equal(linked.length, 0)
  assert(matches.length <= limit && leads.length <= most - limit)
  const ids = matches.map(match => match.record.id)
  for (const lead of leads) {
    assert(ids.includes(lead.seed))
    assert(!lead.via && lead.terms.length >= 2)
  }
  const records = [...ids, ...leads.map(lead => lead.record.id)]
  assert.equal(new Set(records).size, records.length)
  return records
}

function typed(binaries, withTemp) {
  const supportsExpand = new Set(binaries.filter(([, binary]) =>
    execFileSync(binary, ['recall', '--help'], {encoding: 'utf8'}).includes('--expand')).map(([name]) => name))
  return projects.flatMap(({name, split, records, questions}) => withTemp(home => {
    const dir = path.join(home, 'project')
    const bare = path.join(home, 'bare')
    const ids = writeProject(dir, records)
    writeProject(bare, records.map(record => ({...record, links: []})))
    const search = bm25(dir)
    const answers = [['bm25-six', question => search.ids(question, most)]]
    for (const [method, binary] of binaries) {
      const {read} = session(binary, dir, path.join(home, method))
      read('sync')
      answers.push([method, question => {
        const {matches, linked = []} = read('recall', '--local', '--limit', String(limit), question)
        return [...matches, ...linked].map(match => match.record.id)
      }])
      if (method !== 'lorebin' && !supportsExpand.has(method)) continue
      const plain = session(binary, bare, path.join(home, 'unlinked-' + method)).read
      plain('sync')
      if (method === 'lorebin') {
        for (const [label, count] of [['unlinked-three', limit], ['unlinked-six', most]]) {
          answers.push([label, question => plain('recall', '--local', '--limit', String(count), question).matches.map(match => match.record.id)])
        }
      }
      if (supportsExpand.has(method)) {
        answers.push([method === 'lorebin' ? 'expanded' : 'previous-expanded',
          question => expandedIds(plain('recall', '--local', '--expand', '--limit', String(limit), question))])
      }
    }
    return questions.filter(item => item.needs.length).flatMap((item, i) => answers.map(([method, ask]) => {
      const answer = ask(item.question)
      return {area: 'typed', id: `typed-${name}-${String(i + 1).padStart(2, '0')}`, set: name, split, kind: item.kind, method, records: answer,
        ...grade({needs: item.needs.map(key => ids.get(key)), optional: item.optional?.map(key => ids.get(key))}, answer)}
    }))
  }))
}

function weak(binaries, withTemp) {
  const own = projectCases().map(({id, set, split, question, needs}) => ({id, split, question, needs: needs.flat().map(need => need.id), kind: set === 'unrelated' ? 'unrelated' : 'own'}))
  for (const [i, question] of project.unanswered.entries()) {
    own.push({id: `unanswered-${i + 1}`, split: 'open', question, needs: [], kind: 'unanswered'})
  }
  return withTemp(home => {
    const stores = projects.map(({name, split, records, questions}) => {
      const dir = path.join(home, name)
      const ids = writeProject(dir, records)
      return {name, split, dir, questions: questions.map(({question, kind, needs}, i) => ({id: `${name}-${i + 1}`, split, question,
        needs: needs.map(key => ids.get(key)), kind: kind === 'none' ? 'near' : 'own'}))}
    })
    const lore = path.join(home, 'lorebin')
    extractProject(lore)
    stores.push({name: 'lorebin', split: 'open', dir: lore, questions: own})
    return binaries.flatMap(([method, binary]) => stores.flatMap(store => {
      const {read} = session(binary, store.dir, path.join(home, method + '-' + store.name))
      read('sync')
      const others = stores.filter(other => other !== store && other.name !== 'lorebin').flatMap(other => other.questions
        .filter(({needs}) => needs.length).map(item => ({...item, needs: [], kind: 'other', split: [store.split, other.split].includes('held') ? 'held' : 'open'})))
      return [...store.questions, ...others].flatMap(item => {
        const {matches, weak = false, unmatched = []} = read('recall', '--local', '--limit', String(limit), item.question)
        const found = matches.some(match => item.needs.includes(match.record.id))
        if (item.needs.length && !found) return []
        return [{area: 'weak', id: `weak-${store.name}-${item.id}`, kind: item.kind, split: item.split, method, unmatched: unmatched.length,
          grade: item.needs.length ? {trusted: !weak} : {warned: weak || matches.length === 0}}]
      })
    }))
  })
}

module.exports = {projects, typed, weak, expandedIds}
