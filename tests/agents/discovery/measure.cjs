const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')

const targets = {
  pipe: ['a11111111111'],
  order: [],
  bucket: [],
  retry: ['c33333333333'],
  retention: ['e55555555555', 'f66666666666']
}

console.log('trial,case,setup,status,seconds,commands,input,cached_input,output,total,diff_review,lookups,empty_lookups,lookup_errors,supplied,requested,opened,relevant,returned,expected,passed,mistake,evidence_use')
for (const dir of process.argv.slice(2)) {
  const data = JSON.parse(fs.readFileSync(path.join(dir, 'result.json'), 'utf8'))
  const {name, mode, status, seconds, commands, review, lookups, usage} = data
  assert.notEqual(status, 'error')
  if (mode === 'git') assert.equal(lookups.length, 0)
  assert.equal(lookups.filter(call => call.source === 'supplied').length, Number(mode === 'automatic'))
  const calls = lookups.filter(call => ['recall', 'resolve', 'explain', 'review', 'verify', 'search', 'show', 'list', 'doctor', 'why'].includes(call.args[0]))
  const responses = calls.filter(call => call.status === 0 || (call.args[0] === 'doctor' && call.status === 2))
  const ids = source => [...new Set(responses.filter(call => call.source === source).flatMap(call => call.ids))]
  const supplied = ids('supplied')
  const requested = ids('agent')
  const opened = [...new Set(responses.flatMap(call => call.opened))]
  const returned = new Set([...supplied, ...requested])
  const relevant = targets[name].filter(id => returned.has(id)).length
  const empty = responses.filter(call => call.ids.length === 0).length
  const total = usage ? usage.input_tokens + usage.output_tokens : ''
  if (usage) assert(usage.input_tokens >= usage.cached_input_tokens)
  console.log([
    path.basename(dir), name, mode, status, seconds, commands, usage?.input_tokens, usage?.cached_input_tokens,
    usage?.output_tokens, total, mode === 'git' ? 'na' : review.diff, responses.length, empty, calls.length - responses.length, supplied.join(' '), requested.join(' '),
    opened.join(' '), relevant, returned.size, targets[name].length, '', '', ''
  ].join(','))
}
