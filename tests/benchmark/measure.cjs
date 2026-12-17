const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {suite, digest, hash, limit, maxBytes, instruction} = require('../../benchmark/suite.cjs')
const {manifest, verify} = require('../../benchmark/run.cjs')
const answer = require('../../benchmark/adapters/reader.cjs')

function mistype(question) {
  const words = [...question.matchAll(/\b[a-z]{5,}\b/g)].sort((a,b) => b[0].length - a[0].length)
  for (const {0:word, index} of words) {
    for (let j = Math.floor(word.length / 2); j < word.length - 1; j++) {
      if (word[j] === word[j+1]) continue
      const i = index + j
      return question.slice(0,i) + question[i+1] + question[i] + question.slice(i+2)
    }
  }
  throw Error('No eligible word in ' + question)
}

const prompt = instruction + ' Each event is the complete output of a search. Use the record IDs as integers, dropping leading zeroes.'
const followUp = ' If a different search would help, you may instead reply {"result":"search","query":"words","sources":[]} once.'

async function read(question, first, recall) {
  const events = [first.stdout]
  const row = {id:first.id, visible:first.hits, calls:1}
  try {
    let reply = await answer({op:'answer', question, events, instruction:prompt + followUp})
    row.usage = reply.usage
    if (reply.result === 'search') {
      assert(typeof reply.query === 'string' && reply.query.trim() && reply.query.length <= 160)
      const second = recall(reply.query)
      row.followUp = reply.query
      row.visible = [...new Set([...first.hits,...second.hits])]
      events.push(second.stdout)
      row.calls++
      reply = await answer({op:'answer', question, events, instruction:prompt})
      for (const key of Object.keys(row.usage)) row.usage[key] += reply.usage[key]
    }
    row.result = reply.result
    row.sources = reply.sources
  } catch (error) {
    row.error = error.message.slice(0,120)
    delete row.usage
  }
  return row
}

async function trial({id, question, events}, target, tokenizer, reader) {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), 'recall-'))
  const env = {...process.env, HOME:cwd, XDG_DATA_HOME:path.join(cwd,'data'), MEMORY_TARGET:target}
  for (const name of ['GIT_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','OPENAI_API_KEY']) delete env[name]
  function recall(query) {
    const start = performance.now()
    const stdout = execFileSync(target, ['--root', 'project', 'recall', '--limit', String(limit),
      '--max-bytes', String(maxBytes), '--', query], {cwd, env, encoding:'utf8', timeout:30000})
    const readMs = Math.round(performance.now() - start)
    const entries = [...stdout.matchAll(/^(\d{12}) +\[/gm)]
    const hits = entries.map((entry,i) => {
      const source = Number(entry[1])
      const block = stdout.slice(entry.index, entries[i+1]?.index)
      assert(block.includes(events[source-1].text), 'Incomplete evidence for ' + id)
      return source
    })
    assert(hits.length || stdout.includes('No relevant engineering memory'), 'Unrecognized output for ' + id)
    return {id, hits, stdout, bytes:Buffer.byteLength(stdout), tokens:tokenizer?.encode(stdout).length, readMs}
  }
  try {
    const input = JSON.stringify({mode:'rank', op:'put', events})
    execFileSync(process.execPath, [path.join(__dirname,'import.cjs')], {cwd, env, input, timeout:30000})
    const first = recall(question)
    return {first, answer:reader && await read(question, first, recall)}
  } finally {
    fs.rmSync(cwd, {force:true, recursive:true})
  }
}

async function collect(data, target, label, prefix, tokenizer, reader) {
  function save(mode, rows) {
    const meta = manifest(data, mode, label, {external:true, target:hash(fs.readFileSync(target)),
      adapter:hash(fs.readFileSync(__filename)), encoding:tokenizer && 'o200k_base', predictions:digest(rows)})
    const run = {manifest:meta, rows}
    const {totals} = verify(run, data)
    fs.writeFileSync(prefix+'-'+mode+'.json', JSON.stringify(run, null, 2) + '\n', {flag:'wx'})
    const total = key => rows.reduce((n,r) => n+r[key], 0)
    const details = mode === 'answer' ? {followUps:total('calls')-rows.length} :
      {bytes:total('bytes'), tokens:tokenizer && total('tokens')}
    console.log(data.spec.pack, label, mode, JSON.stringify({...totals,...details}))
    if (totals.valid[0] !== totals.valid[1]) process.exitCode = 1
  }
  const results = []
  const width = reader ? 4 : 1
  for (let i=0; i<data.cases.length; i+=width) {
    const batch = data.cases.slice(i,i+width)
    results.push(...await Promise.all(batch.map(item => trial(item, target, tokenizer, reader))))
  }
  save('rank',results.map(r => r.first))
  if (reader) save('answer',results.map(r => r.answer))
}

async function main() {
  const {values, positionals:[dir, ...targets]} = parseArgs({allowPositionals:true, options:{tokens:{type:'boolean'}, reader:{type:'boolean'}}})
  assert(dir && targets.length, 'Use measure.cjs [--tokens] [--reader] NEW_DIR BINARY [BINARY ...]')
  if (values.reader) assert(process.env.OPENAI_API_KEY, 'Set OPENAI_API_KEY for --reader')
  const tokenizer = values.tokens ? require('js-tiktoken').getEncoding('o200k_base') : null
  fs.mkdirSync(dir)
  const pack = path.join(dir,'typos.json')
  const families = require('../../benchmark/packs/standard.json')
  fs.writeFileSync(pack, JSON.stringify(families.map(item => ({...item, question:mistype(item.question)})), null, 2) + '\n')
  for (const [name,data] of [['clean',suite()], ['typo',suite({pack})]]) {
    for (const [i,target] of targets.entries()) {
      const label = 'build-' + (i+1)
      await collect(data, fs.realpathSync(target), label, path.join(dir, name+'-'+label), tokenizer, values.reader)
    }
  }
}

main().catch(error => { console.error(error.message); process.exitCode = 1 })
