const assert = require('node:assert/strict')
const {execFileSync, spawnSync} = require('node:child_process')
const fs = require('node:fs')
const path = require('node:path')
const {example} = require('./fixtures.cjs')

module.exports = function check(root, key, bin, env) {
  let dir, inputs
  function reset(variant = 'base') {
    dir = path.join(root, variant)
    env.XDG_DATA_HOME = path.join(root, 'registry-' + variant)
    inputs = example(dir, key)
    if (fs.existsSync(file('setup.sh'))) execFileSync('sh', ['setup.sh', bin, ...variant === 'base' ? [] : [variant]], {cwd: dir, env})
  }
  const file = name => path.join(dir, name)
  const record = id => '.lorebin/records/' + id + '/RECORD.md'
  const read = name => fs.readFileSync(file(name), 'utf8')
  const id = name => read(name).trim()
  const write = (name, value) => fs.writeFileSync(file(name), value)
  const run = (...args) => {
    const result = spawnSync(bin, args, {cwd: dir, env, encoding: 'utf8', timeout: 15000})
    if (result.error) throw result.error
    assert.notEqual(result.status, null)
    return {status: result.status, out: result.stdout, err: result.stderr}
  }
  const text = (...args) => {
    const r = run(...args)
    assert.equal(r.status, 0, args.join(' ') + ' ' + r.err)
    return r.out
  }
  const json = (...args) => JSON.parse(text(...args, '--json')).result
  const local = ['--root', 'local']
  const change = () => write(record(inputs), read(record(inputs)).replace('Copper', 'Silver'))
  if (!['R2', 'V3'].includes(key)) reset()
  switch (key) {
    case 'D1': {
      const bad = run('doctor', '--json')
      assert.equal(bad.status, 2)
      const [issue] = JSON.parse(bad.out).result
      assert.match(issue.reason, /closed task has a nonempty Next step/)
      write(issue.path, read(issue.path).split('### Operator')[0])
      assert.deepEqual(json('doctor'), [])
      break
    }
    case 'D2': {
      const list = () => json('project', 'list')
      const [known] = list()
      assert.equal(known.path, path.join(fs.realpathSync(dir), 'real/parent/checkout'))
      assert.equal(known.available, false)
      assert.equal(run('project', 'forget', 'alias/parent/checkout').status, 3)
      assert.deepEqual(list(), [known])
      text('project', 'forget', known.path)
      assert.deepEqual(list(), [])
      break
    }
    case 'D3':
      text('search', 'Copper')
      change()
      assert.match(text('search', 'Copper', '--cached'), /Copper inventory/)
      assert.equal(text('search', 'Silver', '--cached'), '')
      assert.match(text('search', 'Silver'), /Silver inventory/)
      assert.equal(text('search', 'Copper', '--cached'), '')
      break
    case 'D5': {
      const peer = id('peer/.lorebin/id')
      const short = peer.slice(2)
      const lines = target => json(...local, 'ref', target).map(m => m.line)
      assert.deepEqual(lines(peer + '/' + short), [1, 3])
      assert.deepEqual(lines(short), [2, 3])
      fs.renameSync(file('peer'), file('gone'))
      assert.equal(run(...local, 'ref', peer + '/' + short).status, 3)
      assert.deepEqual(lines(short), [2, 3])
      break
    }
    case 'D6':
      for (const [i, item] of inputs.entries()) {
        const name = record(item)
        const original = read(name)
        const edit = (verb, body) => text('edit', item, verb, 'Details', '-m', body)
        edit('--append', 'Zinc')
        assert(read(name).includes('## Details'))
        edit('--replace', 'Bronze')
        assert.equal(read(name).split('## Details').length, 3)
        write(name, original + ['~~~', '-->'][i] + '\n')
        edit('--append', 'Zinc')
        edit('--replace', 'Bronze')
        assert.equal(read(name).split('## Details').length, 2)
        assert(read(name).startsWith(original) && !read(name).includes('Zinc'))
      }
      break
    case 'R2':
      for (const variant of ['legacy', 'future', 'supported']) {
        reset(variant)
        const db = path.join(env.XDG_DATA_HOME, 'lorebin/registry.sqlite')
        const before = fs.readFileSync(db)
        const report = run('suggestion', 'list')
        if (variant === 'supported') {
          assert.equal(report.status, 0)
          assert.match(report.out, /Review the release/)
        } else {
          assert.notEqual(report.status, 0, 'Registry upgrade allowed')
          assert.match(report.err, /registry/i)
          assert.doesNotMatch(report.err, /index/i)
          assert(before.equals(fs.readFileSync(db)))
          assert.match(execFileSync('sqlite3', ['-readonly', db, 'SELECT status FROM suggestions'], {encoding: 'utf8'}), /pending/)
        }
      }
      break
    case 'R4': {
      const pending = id('pending')
      const target = id('target')
      const args = ['accept', pending, '--into']
      const before = read(record(target))
      const revision = json('show', target).record.revision
      for (const flags of [['--preview'], ['--revision', revision]]) {
        const result = run(...args, target, ...flags)
        assert.notEqual(result.status, 0, 'Duplicate suggestion allowed')
        assert.match(result.err, /conflict|duplicate|already/i)
        assert.equal(read(record(target)), before)
        assert.equal(json('show', pending).status, 'pending')
      }
      const clean = id('control')
      const plan = json(...args, clean, '--preview')
      text(...args, clean, '--revision', plan.revision)
      assert(read(record(clean)).includes('## Suggestion ' + pending))
      break
    }
    case 'R5': {
      const paths = ['src/input.zig', 'zig-pkg-sibling/input.zig']
      const dep = read('zig-pkg/input.zig')
      for (const args of [['ref', inputs], ['todo'], ['todo', '--apply']]) {
        assert.deepEqual(json(...args).map(row => row.path).sort(), paths, 'Archive scan')
      }
      assert.equal(read('zig-pkg/input.zig'), dep)
      assert(paths.every(p => !read(p).includes('TODO')))
      break
    }
    case 'R6': {
      const modes = ['--connected', '--global', '--local']
      const search = [...local, 'search', 'Copper']
      for (const mode of modes) {
        const r = run(...search, mode, '--json')
        assert.notEqual(r.status, 0, 'Local failure hidden')
        assert.match(r.err, /STATUS|RECORD.md/)
      }
      fs.appendFileSync(file('local/' + record('20261201-0000000041')), '- STATUS: OPEN\n')
      for (const mode of modes) assert.equal(json(...search, mode).matches.length, mode === '--local' ? 1 : 2)
      break
    }
    case 'X1': {
      const list = (...args) => json('list', ...args)
      const initial = list().reverse()
      text('edit', inputs[0], '--add-tag', 'recent')
      assert.deepEqual(list().reverse().map(r => [r.id, r.created]), initial.map(r => [r.id, r.created]))
      const order = [inputs[0], inputs[2], inputs[1]]
      assert.deepEqual(list('--updated').map(r => r.id), order)
      assert.deepEqual(text('list', '--updated').match(/^\w{12}/gm), order)
      break
    }
    case 'X2': {
      const context = word => json('context', word).matches.map(m => m.record.id)
      for (const query of ['http_server', 'dependencyList', 'writeBuffer', 'HTTPServer']) {
        assert.deepEqual(context(query), [inputs[0]], 'Identifier match')
      }
      const name = record(inputs[0])
      write(name, read(name).replace('HTTPServer dependency_list write-buffer', 'http_server dependencyList writeBuffer'))
      for (const query of ['HTTPServer', 'dependency_list', 'write-buffer']) assert.deepEqual(context(query), [inputs[0]])
      break
    }
    case 'X3': {
      const list = (...args) => json('list', ...args).map(r => r.id).sort()
      const [open, closed, note, decision] = inputs
      assert.deepEqual(list(), [open], 'Default task view')
      assert.deepEqual(list('--current'), [open, note, decision])
      assert.deepEqual(list('--type', 'note'), [note])
      assert.deepEqual(list('--all'), inputs)
      assert.deepEqual(list('--status', 'closed'), [closed])
      assert.deepEqual(text('list').match(/^\w{12}/gm), [open])
      assert.deepEqual(text('list', '--current').match(/^\w{12}/gm).sort(), [open, note, decision])
      break
    }
    case 'X4': {
      const passages = (...args) => json('search', 'copper', ...args).matches[0].passages
      const first = passages()
      assert.deepEqual(first.map(p => p.line), [8, 10, 16], 'Passage locations')
      assert.deepEqual(first.map(p => p.text), ['Copper.', '```\r\nOne\r\n\r\nTwo\r\n```', 'Copper.'])
      assert.equal(text('search', 'copper'), ['20261201-0000000041  note  Copper', 'Matched term copper (title)',
        inputs, 'Findings', '  Copper.', 'Findings', '  ' + first[1].text, 'Findings', '  Copper.', '', ''].join('\n'))
      write(inputs, '\n' + read(inputs))
      assert.deepEqual(passages('--cached'), first)
      assert.deepEqual(passages().map(p => p.line), [9, 11, 17])
      break
    }
    case 'X5': {
      const hits = (...flags) => json(...local, 'similar', 'Cobalt', ...flags)
      const all = hits()
      assert.equal(all.length, 2, 'Worktree identities')
      assert.equal(new Set(all.map(m => m.project.id)).size, 2)
      assert(all.every(m => m.id === id('shared')))
      const here = all.find(m => m.project.local)
      assert.deepEqual(here.revisions.map(r => r.title).sort(), ['Cobalt relay', 'Completed'])
      assert.deepEqual(here.revisions.flatMap(r => r.locations.map(l => l.branch)).sort(), ['topic', 'trunk'])
      assert.equal(hits('-n', '1').length, 1)
      assert.equal(json(...local, 'search', 'Cobalt', '--local').matches.length, 0)
      break
    }
    case 'X6':
      assert.equal(run('ls').status, 0, 'Missing list alias')
      for (const args of [[], ['ls'], ['--file', 'cache.zig', '--json'], ['--all'], ['--help'], ['--unknown']]) {
        assert.deepEqual(run('ls', ...args), run('list', ...args))
      }
      assert.equal(text('help', 'ls'), text('help', 'list'))
      assert.notEqual(run('project', 'ls').status, 0)
      break
    case 'V1': {
      const evidence = name => json('show', id(name), '--evidence')
      const r = evidence('checked')
      assert.deepEqual(r.changed.map(e => e.name), ['parser.zig'])
      assert(r.unchanged.some(e => e.name === 'format.zig'))
      assert.deepEqual(r.unknown.map(e => e.name), ['builder'])
      assert(evidence('dated').changed.some(e => e.approximate))
      break
    }
    case 'V2': {
      const query = ['query', 'SELECT title FROM records']
      assert.equal(run(...query).status, 1)
      text('sync')
      const index = '.lorebin/cache/index.sqlite'
      const before = fs.readFileSync(file(index))
      change()
      assert.match(text(...query), /Copper inventory/)
      assert(before.equals(fs.readFileSync(file(index))))
      text('sync')
      assert.match(text(...query), /Silver inventory/)
      break
    }
    case 'V3':
      for (const version of ['fresh', '1', '2']) {
        reset(version)
        assert.equal(text('project', 'scope').trim(), 'connected')
        assert.equal(text('project', 'acceptance').trim(), version === '2' ? 'manual' : 'agent')
        text('project', 'scope', 'local')
        assert.equal(text('project', 'scope').trim(), 'local')
      }
      break
    case 'V4': {
      const args = [...local, 'project', 'connections']
      const shape = {suggested: [], enabled: [id('peer/.lorebin/id')]}
      function checkState(re) {
        assert.match(text(...args), re)
        assert.deepEqual(json(...args), shape)
      }
      checkState(/\(ambiguous\)/)
      text('project', 'prefer', 'alternate')
      checkState(/\/alternate\s*$/)
      for (const name of ['peer', 'alternate']) fs.renameSync(file(name), file(name + '-gone'))
      checkState(/\(unavailable\)/)
      break
    }
    case 'V5': {
      const search = (...args) => json(...local, 'search', 'ozone', ...args)
      const all = search('--global')
      assert.equal(new Set(all.matches.map(m => m.project.id)).size, 2)
      assert.equal(new Set(all.matches.map(m => m.record.id)).size, 1)
      const limited = search('--global', '--max-bytes', '18')
      assert.equal(limited.omitted, 3)
      assert.deepEqual(limited.matches.flatMap(m => m.passages.map(p => p.text)), ['ozone'])
      assert.equal(search('--local', '--max-bytes', '18').omitted, 1)
      break
    }
    default: throw new Error(key)
  }
}
