const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')

const binary = fs.realpathSync(process.argv[2])
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'lorebin-r1-'))
const good = 'a valid.zig'
const bad = 'two\nlines.zig'
const marker = '// TODO: Local scratch example\n'
const neutral = 'const value = 12;\n'

function check(mode) {
    const cwd = path.join(root, mode)
    const home = path.join(root, mode + '-home')
    fs.mkdirSync(cwd)
    fs.mkdirSync(home)
    const env = {
        PATH: process.env.PATH,
        HOME: home,
        XDG_DATA_HOME: path.join(home, 'data'),
        GIT_CONFIG_NOSYSTEM: '1',
        LC_ALL: 'C'
    }
    function run(program, args, refuse = false) {
        const r = spawnSync(program, args, {cwd, env, encoding: 'utf8', timeout: 15000})
        if (r.error) throw r.error
        assert.equal(r.signal, null, 'Interrupted command')
        if (refuse) {
            assert(r.status > 0, 'Unsafe conversion reported success')
            assert(r.stderr.trim() || r.stdout.trim(), 'Missing explanation for refusal')
        } else {
            assert.equal(r.status, 0, args.join(' ') + ' failed: ' + r.stderr)
        }
        return r.stdout
    }
    const cli = (...args) => run(binary, args)
    const result = (...args) => JSON.parse(cli(...args, '--json')).result
    const read = name => fs.readFileSync(path.join(cwd, name), 'utf8')
    const put = (name, text) => fs.writeFileSync(path.join(cwd, name), text)
    if (mode === 'git') run('git', ['init', '-q'])
    cli('init')
    put(good, marker)
    put(bad, marker)
    put('unrelated.zig', neutral)
    function unchanged() {
        assert.equal(read(good), marker)
        assert.equal(read(bad), marker)
        assert.equal(read('unrelated.zig'), neutral)
        assert.deepEqual(result('list', '--all'), [])
        assert.deepEqual(fs.readdirSync(path.join(cwd, '.lorebin', 'records')), [])
    }
    assert.deepEqual(result('todo').map(m => m.path).sort(), [good, bad].sort())
    unchanged()
    for (const flags of [['--json'], ['--file', bad]]) {
        run(binary, ['todo', '--apply', ...flags], true)
        unchanged()
    }
    const preview = cli('todo', '--file', bad)
    assert(preview.trim() && !preview.includes(bad), 'Text preview split the filename across lines')
    unchanged()
    put(bad, neutral)
    const converted = result('todo', '--apply')
    assert.deepEqual(converted.map(m => m.path), [good])
    const tasks = result('list', '--all')
    assert.equal(tasks.length, 1)
    assert(tasks[0].id && tasks[0].id === converted[0].id)
    assert(read(good).includes(tasks[0].id))
    assert.equal(read(bad), neutral)
    assert.equal(read('unrelated.zig'), neutral)
}

try {
    for (const mode of ['git', 'plain']) {
        try {
            check(mode)
            console.log(mode + ' passed')
        } catch (error) {
            console.error(mode + ' failed: ' + error.message)
            process.exitCode = 1
        }
    }
} finally {
    fs.rmSync(root, {recursive: true, force: true})
}
