const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const perform = require('./adapter.cjs')

function importNote(project, source, text) {
  assert(Number.isSafeInteger(source) && source > 0)
  const id = String(source).padStart(12, '0')
  const dir = path.join(project, '.lorebin/records', id)
  const timestamp = new Date(Date.UTC(2020,0,1) + source).toISOString()
  const header = '# Project note\n\n- TYPE: finding\n- CREATED: ' + timestamp + '\n- UPDATED: ' + timestamp
  fs.mkdirSync(dir)
  fs.writeFileSync(path.join(dir, 'RECORD.md'), header + '\n\n' + text + '\n')
  return id
}

console.log(JSON.stringify(perform(importNote)))
