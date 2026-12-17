#!/usr/bin/env node
const fs = require('node:fs')
const {execFileSync, spawnSync} = require('node:child_process')
const path = require('node:path')
const {createHash} = require('node:crypto')

function reviewHash(repo, mode) {
  const args = ['diff', '--no-ext-diff', '--binary']
  if (mode === 'staged') args.push('--cached')
  return createHash('sha256').update(execFileSync('git', args, {cwd: repo})).digest('hex')
}

function lookup(repo, source, args) {
  const start = performance.now()
  const env = {...process.env, XDG_DATA_HOME: path.join(repo, '.lorebin/data')}
  const result = spawnSync(path.join(repo, '.lorebin/bin'), args, {cwd: repo, env, encoding: 'utf8'})
  if (result.error) throw result.error
  const {stdout, stderr, status} = result
  const lines = (stdout + stderr).split('\n')
  let ids = lines.flatMap(line => line.match(/^[a-z0-9]{12}(?=  )/) || [])
  let warnings = lines.map(line => line.trimStart()).filter(line => /^(Recheck[: ]|Changed:|Since check:|Warning:|Unknown:|Conflict:)|competing current decision/.test(line))
  if (args[0] === 'doctor') ids = [...new Set((stdout + stderr).match(/\b[a-z0-9]{12}\b/g) || [])]
  if (status === 0 && args.includes('--json')) {
    const data = JSON.parse(stdout).result
    const items = Array.isArray(data) ? data : data.matches || data.candidates || [data]
    ids = items.map(item => item.record?.id || item.id).filter(Boolean)
    warnings = data.warnings || data.changed || []
  }
  const review = ['why', 'review'].includes(args[0]) && (args.find(arg => arg === '--diff' || arg === '--staged') || (args[0] === 'review' && '--diff'))
  const mode = review ? review.slice(2) : null
  const record = {
    source, args, status, ids, opened: ['show', 'verify', 'explain'].includes(args[0]) ? ids : [], warnings,
    mode, hash: mode && reviewHash(repo, mode), ms: Math.round(performance.now() - start)
  }
  fs.appendFileSync(path.join(repo, '.lorebin/lookups.jsonl'), JSON.stringify(record) + '\n')
  return result
}

if (require.main === module) {
  const args = process.argv.slice(2)
  if (!['recall', 'resolve', 'explain', 'review', 'verify', 'search', 'show', 'why', 'list', 'doctor', 'help', '--help', 'skill'].includes(args[0]) ||
      (args[0] === 'verify' && args.includes('--now')) ||
      (args[0] === 'skill' && args[1] !== 'show') || args.some(arg => /^--(root|project|global|connected)/.test(arg))) {
    console.error('Use read-only local memory commands, help or skill show.')
    process.exit(2)
  }
  const result = lookup(__dirname, 'agent', args)
  process.stdout.write(result.stdout)
  process.stderr.write(result.stderr)
  process.exitCode = result.status ?? 1
}

module.exports = {lookup, reviewHash}
