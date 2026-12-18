const assert = require('node:assert/strict')
const {execFileSync} = require('node:child_process')
const fs = require('node:fs')

function git(args, input) {
  return execFileSync('git', args, {input, encoding:'utf8', env:{...process.env, GIT_CONFIG_NOSYSTEM:'1'}})
}

function perform({mode, op, events, question, limit, maxBytes}) {
  assert.equal(mode, 'rank')
  if (op === 'put') {
    fs.mkdirSync('history')
    git(['init', '--quiet', '--bare', 'history'])
    const commits = events.map(({source,text}) => {
      assert(Number.isSafeInteger(source) && source > 0)
      return 'commit refs/heads/notes\ncommitter Tester <' + source + '@example.invalid> ' +
        (1600000000 + source) + ' +0000\ndata ' + Buffer.byteLength(text) + '\n' + text + '\n\n'
    })
    git(['--git-dir=history', 'fast-import', '--quiet'], commits.join(''))
    return {ok:true}
  }
  assert.equal(op, 'rank')
  const common = new Set('a an the and or of on in at to for from by with is are was were how what which many did do does should may must can we it'.split(' '))
  const words = question.toLowerCase().match(/[\p{L}\p{N}]+/gu) || []
  const terms = words.filter(word => !common.has(word))
  if (!terms.length) return {hits:[]}
  const pattern = '(^|[^[:alnum:]])(' + terms.join('|') + ')([^[:alnum:]]|$)'
  const log = git(['--git-dir=history', 'log', 'refs/heads/notes', '-i', '-E', '--grep=' + pattern,
    '-n', String(limit), '-z', '--format=%ce%x00%B']).split('\0')
  const hits = []
  for (let i = 0; i + 1 < log.length; i += 2) {
    maxBytes -= Buffer.byteLength(log[i+1])
    if (maxBytes < 0) break
    hits.push(parseInt(log[i], 10))
  }
  return {hits}
}

console.log(JSON.stringify(perform(JSON.parse(fs.readFileSync(0,'utf8')))))
