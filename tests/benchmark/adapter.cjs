const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')

const binary = process.env.MEMORY_TARGET
assert(binary, 'Pass --target with the path to the executable')
const input = JSON.parse(fs.readFileSync(0, 'utf8'))
const project = path.resolve('project')
const run = (...args) => execFileSync(binary, ['--root', project, ...args], {encoding: 'utf8'}).trim()
const query = (...args) => JSON.parse(run(...args, '--json')).result
const index = 'sources.json'
const records = fs.existsSync(index) ? JSON.parse(fs.readFileSync(index, 'utf8')) : {}
const hash = text => createHash('sha256').update(text).digest('hex')

function perform(importNotes) {
  switch (input.op) {
    case 'put':
      if (!fs.existsSync(index)) {
        fs.mkdirSync(project)
        run('init')
      }
      if (importNotes) assert(input.mode === 'rank' && !fs.existsSync(index))
      for (const {source, text} of input.events) {
        let id = records[source]?.id
        if (importNotes) id = importNotes(project, source, text)
        else if (id) run('edit', id, '--replace', 'Note', '-m', text)
        else {
          const content = input.mode === 'state' ? '## Note\n\n' + text : text
          id = run('remember', 'Project note', '--type', 'finding', '-m', content)
        }
        records[source] = {id, hash: hash(text)}
      }
      if (importNotes) run('sync')
      fs.writeFileSync(index, JSON.stringify(records))
      return {ok: true}
    case 'forget': {
      const {id} = records[input.source]
      const preview = query('remove', id, '--dry-run')
      run('remove', id, '--revision', preview.revision)
      delete records[input.source]
      fs.writeFileSync(index, JSON.stringify(records))
      return {ok: true}
    }
    case 'inspect': {
      run('sync')
      const events = query('list', '--all').map(({id}) => {
        const text = query('show', id, '--full').text
        const heading = '\n## Note\n\n'
        assert(text.includes(heading))
        return {source: sourceOf(id), text: text.slice(text.indexOf(heading) + heading.length).trimEnd()}
      })
      return {events}
    }
    case 'rank': {
      const {matches} = JSON.parse(run('recall', '--limit', String(input.limit), '--max-bytes', String(input.maxBytes), '--json', '--', input.question)).result
      const hits = matches.map(match => {
        const source = sourceOf(match.record.id)
        assert(match.passages.some(p => hash(p.text) === records[source].hash), 'Missing or clipped evidence')
        return source
      })
      return {hits}
    }
    default:
      throw Error('This adapter supports rank and state')
  }
}

function sourceOf(id) {
  const key = Object.keys(records).find(k => records[k].id === id)
  assert(key, 'Unexpected record')
  return Number(key)
}

if (require.main === module) console.log(JSON.stringify(perform()))
module.exports = perform
