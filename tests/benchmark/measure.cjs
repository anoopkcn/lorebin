const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const {parseArgs} = require('node:util')
const {suite, digest, hash, limit, maxBytes, instruction} = require('../../benchmark/suite.cjs')
const {manifest} = require('../../benchmark/run.cjs')
const {summarize} = require('../../benchmark/report.cjs')
const answer = require('../../benchmark/adapters/reader.cjs')
const families = require('../../benchmark/packs/standard.json')

function tokenizer(required = false) {
  try {
    return require('js-tiktoken').getEncoding('o200k_base')
  } catch (error) {
    if (error.code !== 'MODULE_NOT_FOUND') throw error
    if (required) throw Error('Run npm ci --prefix tests/benchmark --ignore-scripts to count o200k_base tokens')
    return null
  }
}

function mistype(question) {
  const words = [...question.matchAll(/\b[a-z]{5,}\b/g)].sort((a,b) => b[0].length - a[0].length)
  for (const {0:word, index} of words) {
    for (let j = Math.floor(word.length / 2); j < word.length - 1; j++) {
      if (word[j] === word[j+1]) continue
      const typo = word.slice(0,j) + word[j+1] + word[j] + word.slice(j+2)
      return {word, typo, question:question.slice(0,index) + typo + question.slice(index+word.length)}
    }
  }
  throw Error('No eligible word in ' + question)
}

function typoSuite(dir) {
  const pack = path.join(dir,'typos.json')
  const changed = families.map(item => ({...item, question:mistype(item.question).question}))
  fs.writeFileSync(pack, JSON.stringify(changed, null, 2) + '\n', {flag:'wx'})
  return suite({pack})
}

const unrelated = new Map(families.map(({name},i) => [name, families.at(i-1).question]))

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
      row.followUpOutput = second.stdout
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

async function trial({id, name, variant, question, events}, target, {encoding, reader, probes}) {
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
    return {id, hits, stdout, bytes:Buffer.byteLength(stdout), tokens:encoding?.encode(stdout).length, readMs}
  }
  try {
    const input = JSON.stringify({mode:'rank', op:'put', events})
    execFileSync(process.execPath, [path.join(__dirname,'import.cjs')], {cwd, env, input, timeout:30000})
    const first = recall(question)
    if (probes) {
      const request = 'Work read-only in this repository. Use git log to check the history. '+question+
        ' Respond with a JSON object containing the answer and supporting records. Use null for unknown values.'
      first.prompt = {id,question:request,hits:recall(request).hits}
      if (variant === 'base') {
        const other = unrelated.get(name)
        first.unrelated = {...recall(other), question:other}
      }
    }
    return {first, answer:reader && await read(question, first, recall)}
  } finally {
    fs.rmSync(cwd, {force:true, recursive:true})
  }
}

async function measure(data, target, label, prefix, options) {
  function save(mode, rows) {
    const meta = manifest(data, mode, label, {external:true, target:hash(fs.readFileSync(target)),
      adapter:hash(fs.readFileSync(__filename)), encoding:options.encoding && 'o200k_base', predictions:digest(rows)})
    const run = {manifest:meta, rows}
    const result = summarize(data, run)
    fs.writeFileSync(prefix+'-'+mode+'.json', JSON.stringify(run, null, 2) + '\n', {flag:'wx'})
    if (result.totals.valid[0] !== rows.length) process.exitCode = 1
    return result
  }
  const results = []
  const width = options.reader ? 4 : 1
  for (let i=0; i<data.cases.length; i+=width) {
    const batch = data.cases.slice(i,i+width)
    results.push(...await Promise.all(batch.map(item => trial(item, target, options))))
  }
  const rank = save('rank',results.map(r => r.first))
  const answers = options.reader && save('answer',results.map(r => r.answer))
  return {data, rank, answers}
}

async function main() {
  const {values, positionals:[dir, ...targets]} = parseArgs({allowPositionals:true, options:{tokens:{type:'boolean'}, reader:{type:'boolean'}}})
  assert(dir && targets.length, 'Use measure.cjs [--tokens] [--reader] NEW_DIR BINARY [BINARY ...]')
  if (values.reader) assert(process.env.OPENAI_API_KEY, 'Set OPENAI_API_KEY for --reader')
  const encoding = values.tokens ? tokenizer(true) : null
  fs.mkdirSync(dir)
  for (const [name,data] of [['clean',suite()], ['typo',typoSuite(dir)]]) {
    for (const [i,target] of targets.entries()) {
      const label = 'build-' + (i+1)
      const prefix = path.join(dir, name+'-'+label)
      const {rank, answers} = await measure(data, fs.realpathSync(target), label, prefix, {encoding, reader:values.reader})
      const total = key => rank.rows.reduce((n,r) => n+r[key], 0)
      console.log(data.spec.pack, label, 'rank', JSON.stringify({...rank.totals, bytes:total('bytes'), tokens:encoding && total('tokens')}))
      if (answers) console.log(data.spec.pack, label, 'answer', JSON.stringify({...answers.totals, followUps:answers.stats.calls-answers.rows.length}))
    }
  }
}

if (require.main === module) main().catch(error => { console.error(error.message); process.exitCode = 1 })
module.exports = {measure, mistype, tokenizer, typoSuite}
