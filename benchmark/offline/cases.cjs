const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')

const root = path.resolve(__dirname, '../..')
const project = require('../cases/project.json')
const families = require('../cases/engineering.json')
const variants = ['base', 'change', 'noise', 'gap']
const flat = text => text.replace(/\s+/g, ' ').trim()

function mistype(question) {
  const words = [...question.matchAll(/\b[a-z]{5,}\b/g)].sort((a, b) => b[0].length - a[0].length)
  for (const {0: word, index} of words) {
    for (let i = Math.floor(word.length / 2); i < word.length - 1; i++) {
      if (word[i] === word[i + 1]) continue
      const typo = word.slice(0, i) + word[i + 1] + word[i] + word.slice(i + 2)
      return question.slice(0, index) + typo + question.slice(index + word.length)
    }
  }
  throw Error('No word to misspell in: ' + question)
}

function projectCases() {
  const cases = project.questions.map(({source, split, question, evidence}, i) => ({
    id: 'project-' + String(i + 1).padStart(2, '0'), set: 'project', split, question,
    typo: mistype(question), needs: [[{id: source, text: evidence}]]
  }))
  const unrelated = project.unrelated.map(({split, question}, i) => ({
    id: 'unrelated-' + String(i + 1).padStart(2, '0'), set: 'unrelated', split, question, needs: []
  }))
  return [...cases, ...unrelated]
}

const noteId = source => String(source).padStart(12, '0')

function engineeringCases() {
  return families.flatMap(family => variants.map(variant => {
    const edit = family[variant]
    const {result, sources, alternatives = []} = variant === 'noise' ? family.base : edit
    const notes = family.history.map((text, i) => ({
      id: noteId(i + 1), text: variant !== 'base' && edit.source === i + 1 ? edit.text : text
    }))
    const needs = result === 'unknown' ? [] : [sources, ...alternatives].map(ids => ids.map(n => notes[n - 1]))
    return {id: family.name + '-' + variant, set: result === 'unknown' ? 'incomplete' : 'engineering',
      question: family.question, typo: mistype(family.question), notes, needs}
  }))
}

function snapshot(id, text, importedAt) {
  const at = text.match(/^- CREATED: (.+)$/m)[1]
  const statement = createHash('sha256').update(id).update(text).digest('hex')
  const actions = [{id, action: 'create', statement, created: {at, actor: 'fixture'}}]
  if (/^- STATUS: CLOSED$/m.test(text)) {
    actions.push({id: 'import-' + id, action: 'close', statement, created: {at: importedAt, actor: 'fixture'}, data: {result: 'unknown'}})
  }
  return text.replace(/^- CREATED: .+$/m, line => [line, ...actions.map(action => '- ACTION: ' + JSON.stringify(action))].join('\n'))
}

function writeRecord(dir, {id, title = 'Project note', text, type = 'fact', fields = []}, minute) {
  const target = path.join(dir, '.lorebin/records', id)
  const time = new Date(Date.UTC(2020, 0, 1) + minute * 60000).toISOString()
  fs.mkdirSync(target, {recursive: true})
  fs.writeFileSync(path.join(target, 'RECORD.md'),
    snapshot(id, `# ${title}\n\n- TYPE: ${type}\n- CREATED: ${time}\n- UPDATED: ${time}\n${fields.map(field => `- ${field}\n`).join('')}\n${text}\n`, time), {flag: 'wx'})
}

function initProject(dir) {
  const id = createHash('sha256').update(path.basename(dir)).digest('hex').slice(0, 16)
  fs.mkdirSync(path.join(dir, '.lorebin/records'), {recursive: true})
  fs.writeFileSync(path.join(dir, '.lorebin/id'), `p-${id}\n`, {flag: 'wx'})
}

function writeProject(dir, records) {
  initProject(dir)
  const ids = new Map(records.map(({key}, i) => [key, String(i + 1).padStart(12, '0')]))
  records.forEach(({key, type, title, text, links}, i) => {
    const fields = links.map(([verb, target, property]) => {
      assert(ids.has(target), 'Unknown memory: ' + target)
      const field = verb.toUpperCase()
      return `${field}: ${ids.get(target)}${property ? '+' + property : ''}`
    })
    if (type === 'task') fields.unshift('STATUS: OPEN')
    writeRecord(dir, {id: ids.get(key), type, title, text, fields}, i)
  })
  return ids
}

function archiveProject(dir, revision, part = '.lorebin') {
  fs.mkdirSync(dir, {recursive: true})
  const archive = execFileSync('git', ['-C', root, 'archive', revision, part], {maxBuffer: 1 << 28})
  execFileSync('tar', ['-xf', '-', '-C', dir], {input: archive})
}

function extractProject(dir, part = '.lorebin') {
  archiveProject(dir, project.revision, part)
  const importedAt = new Date(execFileSync('git', ['-C', root, 'show', '-s', '--format=%cI', project.revision], {encoding: 'utf8'}).trim()).toISOString()
  const base = path.join(dir, '.lorebin/records')
  for (const id of fs.readdirSync(base)) {
    const file = path.join(base, id, 'RECORD.md')
    const text = fs.readFileSync(file, 'utf8')
    const updated = text.replace(/^- ACTION: .*\n/gm, '').replace(/^- DEPENDS-ON:/gm, '- REQUIRES:').replace(/^- SUPERSEDES: (.+)$/gm, (_, targets) => {
      assert(text.includes('- TYPE: rule'))
      return '- EXTENDS: ' + targets.split(', ').map(target => target + '+supersedes').join(', ')
    }).replace(/^- CONTRADICTS: k35zp617errb$/m, '- SOURCE: k35zp617errb')
    fs.writeFileSync(file, snapshot(id, updated, importedAt))
  }
}

function filler(index) {
  const bytes = createHash('sha256').update('filler:' + index).digest()
  const pick = (list, n) => list[bytes[n] % list.length]
  const area = pick(['backup', 'checkout', 'queue', 'replica', 'build', 'worker', 'import', 'export'], 0)
  const host = pick(['amber', 'birch', 'cedar', 'delta', 'ember', 'flint', 'grove', 'heron'], 1) + bytes[2]
  const title = `The ${area} trial ${index} on ${host} took ${bytes.readUInt16BE(3)} seconds`
  const text = `Trial ${index} ran the ${area} job on ${host} with ${1 + bytes[5] % 64} threads and ${bytes[6]} MiB of memory.\n\n` +
    `The ${pick(['network', 'disk', 'scheduler', 'cache'], 7)} limited the run. Repeat it after the next ${area} change.`
  return {id: '0' + String(index).padStart(11, '0'), title, text}
}

function checkCases(cases) {
  assert.equal(new Set(cases.map(item => item.id)).size, cases.length, 'Duplicate case')
  for (const {id, needs} of cases) {
    for (const set of needs) {
      assert(set.length > 0 && set.length <= 3, id + ': needs one to three records')
      assert(set.reduce((n, need) => n + Buffer.byteLength(need.text), 0) <= 2400, id + ': evidence exceeds the budget')
    }
  }
}

module.exports = {project, flat, mistype, projectCases, engineeringCases, initProject, writeRecord, writeProject, archiveProject, extractProject, filler, checkCases}
