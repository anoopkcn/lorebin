const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {createHash, randomBytes} = require('node:crypto')
const {schedule} = require('./fixtures.cjs')

const [, , root, blind] = process.argv
const read = file => fs.readFileSync(file, 'utf8')
const distinct = ids => [...new Set(ids)]
const ids = items => distinct(items.flatMap(item => item.ids)).join(' ')
const inputs = new Map()
const masks = new Map()
process.umask(0o077)
if (blind) fs.mkdirSync(blind)
else console.log('run,case,model,setup,status,seconds,calls,input,cached_read,cached_write,output,total,lookups,errors,empty,first_three,returned,opened,warnings,diff_review,artifact_sha256,passed,mistake,evidence_use')

for (const [run, key, model, mode] of schedule) {
  const dir = path.join(root, run)
  const privateFile = name => read(path.join(dir, name))
  const data = JSON.parse(privateFile('result.json'))
  const {status, usage, elapsed, calls, lookups} = data
  assert.deepEqual([data.id, data.key, data.model, data.mode], [run, key, model, mode])
  assert(['ok', 'timeout'].includes(status))
  const input = privateFile('inputs.json')
  if (inputs.has(key)) assert.equal(input, inputs.get(key))
  inputs.set(key, input)
  if (mode === 'git') assert.equal(lookups.length, 0)
  const patch = privateFile('patch')
  const answer = status === 'ok' ? privateFile('answer') : 'Timeout'
  if (blind) {
    const label = randomBytes(6).toString('hex')
    masks.set(label, run)
    const text = answer.replaceAll(path.resolve(dir), '[trial]').replace(/\b1000000000\d\d\b/g, '[record]')
    fs.writeFileSync(path.join(blind, label), [key, text, patch].join('\n\n'))
    continue
  }
  const queries = lookups.filter(l => ['search', 'show', 'why', 'doctor', 'list'].includes(l.args[0]))
  const ok = queries.filter(l => l.status === 0 || (l.status === 2 && l.args[0] === 'doctor'))
  const first = ok.find(l => l.args[0] === 'search')
  const review = ok.findLast(l => l.mode === 'diff')
  const reviewState = review ? (review.hash === createHash('sha256').update(patch).digest('hex') ? 'current' : 'stale') : patch ? 'missing' : 'na'
  const total = usage ? usage.input_tokens + usage.output_tokens : ''
  if (usage) assert(usage.input_tokens >= usage.cached_input_tokens)
  const artifact = createHash('sha256').update(JSON.stringify([input, data, answer, patch, privateFile('commands.json')])).digest('hex')
  console.log([run, key, model, mode, status, elapsed, calls, usage?.input_tokens, usage?.cached_input_tokens,
    usage?.cache_write_input_tokens, usage?.output_tokens, total, queries.length, queries.length - ok.length,
    ok.filter(l => l.ids.length === 0).length, first?.ids.slice(0, 3).join(' '), ids(ok),
    distinct(ok.flatMap(l => l.opened)).join(' '), ok.filter(l => l.warnings.length).length, reviewState,
    artifact, status === 'timeout' ? 'no' : '', '', ''].join(','))
}
if (blind) fs.writeFileSync(path.join(root, 'review-key.json'), JSON.stringify(Object.fromEntries(masks)), {flag: 'wx'})
