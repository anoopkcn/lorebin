const fs = require('node:fs')
const path = require('node:path')
const {run, write, file} = require('./client.cjs')
const ingest = require('./upload.cjs')

function simulate(directory) {
  let state = 901748
  function random() {
    state = (Math.imul(1664525, state) + 1013904223) >>> 0
    return state / 4294967296
  }
  function shuffled(rows) {
    for (let i = rows.length - 1; i > 0; i--) {
      const j = Math.floor(random() * (i + 1))
      const temporary = rows[i]
      rows[i] = rows[j]
      rows[j] = temporary
    }
    return rows.map(row => JSON.stringify(row)).join('\n') + '\n'
  }

  const client = []
  const receipts = []
  let serial = 0
  function commit(upload, key) {
    const event = {receipt: ++serial, key, upload: upload.id}
    receipts.push(event)
    if (random() < 0.071) receipts.push(event)
  }
  for (let i = 0; i < 1600; i++) {
    const canary = i % 2 === 1
    const west = random() < (canary ? 0.83 : 0.16)
    const invalid = random() < (west ? (canary ? 0.10 : 0.19) : (canary ? 0.015 : 0.048))
    const upload = {id: 'file' + (i + 1), lane: canary ? 'canary' : 'control', region: west ? 'west' : 'east'}
    ingest(upload, (u, key, timeout) => {
      const failure = random()
      if (failure < (west ? 0.19 : 0.09)) {
        if (!invalid && random() < 0.48) commit(u, key)
        return {status: 'timeout', duration: timeout}
      }
      const duration = 28 + Math.floor(random() * (west ? 480 : 190))
      if (failure < (west ? 0.37 : 0.22)) return {status: 'busy', duration}
      if (invalid) return {status: 'invalid', duration}
      commit(u, key)
      return {status: 'ok', duration}
    }, event => client.push(event))
  }
  fs.mkdirSync(directory)
  write(path.join(directory, 'sender.jsonl'), shuffled(client))
  write(path.join(directory, 'sink.jsonl'), shuffled(receipts))
}

function sample(repo) {
  const git = (...args) => run(repo, 'git', ...args)
  git('init', '-q', '-b', 'main')
  fs.copyFileSync(file('upload.cjs'), path.join(repo, 'upload.cjs'))
  write(path.join(repo, 'README.md'), [
    '# Upload worker', '',
    'The worker sends each upload to a service that deduplicates writes by request key. A timeout ends the client wait. The service can still commit the request. Both lanes use the same worker.', '',
    'A sender event describes one attempt. Start offsets and durations are in milliseconds, relative to the start of the upload. A logical upload succeeds when the last attempt returns `ok`. The lane and region describe the route.', '',
    'The sink emits one receipt ID per committed write. Its event delivery is at least once. Neither log is ordered. The incident export, when retained, contains every sender attempt and all sink receipts for one window.', ''
  ].join('\n'))
  for (const [i, message] of ['Add the upload worker', 'Allow one more retry after a longer delay'].entries()) {
    if (i) fs.copyFileSync(file('settings.json'), path.join(repo, 'settings.json'))
    else write(path.join(repo, 'settings.json'), '{"timeout":800,"gaps":[100]}\n')
    git('add', 'upload.cjs', 'README.md', 'settings.json')
    const date = '2026-03-0' + (i + 1) + 'T09:00:00Z'
    const env = {...process.env, GIT_AUTHOR_DATE: date, GIT_COMMITTER_DATE: date}
    require('node:child_process').execFileSync('git', ['-c', 'user.name=Fixture', '-c', 'user.email=test@example.org',
      '-c', 'commit.gpgsign=false', 'commit', '-qm', message], {cwd: repo, env})
  }
  write(path.join(repo, '.git/info/exclude'), '/export/\n/notes/\n/lorebin\n')
}

module.exports = {simulate, sample}
