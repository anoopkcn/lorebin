const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const assert = require('node:assert/strict')

function isolated(dir,cli,env) {
  const trial = fs.realpathSync(dir)
  assert(trial !== '/' && trial !== os.homedir())
  assert(fs.existsSync(path.join(trial,'project','.git')))
  if (process.platform==='darwin') {
    const bin = path.join(trial,'bin')
    fs.mkdirSync(bin,{recursive:true})
    fs.writeFileSync(path.join(bin,'mktemp'),[
      '#!/bin/sh',
      'if [ "$#" -eq 1 ] && [ "$1" = -d ]; then exec /usr/bin/mktemp -d "$TMPDIR/tmp.XXXXXXXX"; fi',
      'if [ "$#" -eq 0 ]; then exec /usr/bin/mktemp "$TMPDIR/tmp.XXXXXXXX"; fi',
      'exec /usr/bin/mktemp "$@"',''
    ].join('\n'),{mode:0o700,flag:'wx'})
    env.PATH = bin+path.delimiter+env.PATH
    const home = fs.realpathSync(os.homedir())
    const sub = value=>'(subpath '+JSON.stringify(value)+')'
    const allow = [trial,...['.pi/agent/bin','.pi/agent/install','.local/bin','.local/zig'].map(p=>path.join(home,p))]
    const profile = [
      '(version 1)',
      '(allow default)',
      '(deny file-write*)',
      '(allow file-write* '+sub(trial)+' (literal "/dev/null"))',
      '(deny file-read-data '+sub(home)+' '+sub(path.dirname(trial))+')',
      '(allow file-read-data '+allow.map(sub).join(' ')+')'
    ].join('\n')
    return ['/usr/bin/sandbox-exec','-p',profile,cli]
  }
  if (process.platform==='linux') {
    return ['bwrap','--die-with-parent','--unshare-pid','--ro-bind','/','/','--dev','/dev','--proc','/proc',
      '--tmpfs','/tmp','--bind',trial,trial,'--chdir',path.join(trial,'project'),'--',cli]
  }
  throw new Error('Pi benchmark sessions require sandbox-exec on macOS or bubblewrap on Linux')
}

module.exports = {isolated}
