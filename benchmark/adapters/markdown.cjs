const assert = require('node:assert/strict')
const fs = require('node:fs')

function words(text) {
  return new Set(text.toLowerCase().match(/[\p{L}\p{N}]+/gu))
}

function perform({mode, op, events, question, limit, maxBytes}) {
  assert.equal(mode, 'rank')
  if (op === 'put') {
    fs.mkdirSync('notes')
    for (const {source, text} of events) {
      assert(Number.isSafeInteger(source) && source > 0)
      fs.writeFileSync('notes/' + source + '.md', text, {flag:'wx'})
    }
    return {ok:true}
  }
  assert.equal(op, 'rank')
  const query = words(question)
  const ranked = fs.readdirSync('notes').map(file => {
    const text = fs.readFileSync('notes/' + file, 'utf8')
    const score = [...words(text)].filter(word => query.has(word)).length
    return {source:parseInt(file, 10), score, bytes:Buffer.byteLength(text)}
  })
  ranked.sort((a,b) => b.score - a.score || b.source - a.source)
  const hits = []
  for (const {source, bytes} of ranked) {
    if (hits.length === limit || bytes > maxBytes) break
    hits.push(source)
    maxBytes -= bytes
  }
  return {hits}
}

console.log(JSON.stringify(perform(JSON.parse(fs.readFileSync(0,'utf8')))))
