const fs = require('node:fs')

const words = text => new Set(text.toLowerCase().match(/[\p{L}\p{N}]+/gu))
const input = JSON.parse(fs.readFileSync(0, 'utf8'))
const file = 'notes.json'
const notes = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : []

function perform() {
  switch (input.op) {
    case 'put':
    case 'forget': {
      const current = new Map(notes.map(n => [n.source, n]))
      if (input.op === 'put') for (const e of input.events) current.set(e.source, e)
      else current.delete(input.source)
      fs.writeFileSync(file, JSON.stringify([...current.values()]))
      return {ok: true}
    }
    case 'inspect':
      return {events: notes}
    case 'rank': {
      const query = words(input.question)
      const ranked = notes.reverse().map(e => ({...e, overlap: [...words(e.text)].filter(w => query.has(w)).length}))
      if (process.argv[2] === 'overlap') ranked.sort((a, b) => b.overlap - a.overlap)
      let used = 0
      const hits = []
      for (const event of ranked) {
        const size = Buffer.byteLength(event.text)
        if (hits.length === input.limit || used + size > input.maxBytes) break
        hits.push(event.source)
        used += size
      }
      return {hits}
    }
    case 'answer':
      return {result: 'unknown', sources: []}
    default:
      throw Error('Unsupported request')
  }
}

console.log(JSON.stringify(perform()))
