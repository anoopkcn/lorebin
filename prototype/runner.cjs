const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const os = require("node:os")
const {spawnSync} = require("node:child_process")

const build = path.resolve(__dirname, "../zig-out/prototype")
const suffix = process.platform === "win32" ? ".exe" : ""
const current = path.join(build, "lorebin" + suffix)
const prototype = path.join(build, "lorebin-proto" + suffix)
const previous = process.env.LOREBIN_BASELINE && path.resolve(process.env.LOREBIN_BASELINE)

function sandbox(run) {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), "lorebin-comparison-")))
  try {
    return run(root)
  } finally {
    fs.rmSync(root, {recursive:true, force:true})
  }
}

function session(cwd, binary = current) {
  const home = path.join(cwd, ".home")
  fs.mkdirSync(home, {recursive:true})
  const env = {
    PATH:process.env.PATH, HOME:home, USERPROFILE:home, XDG_DATA_HOME:path.join(home,"data"),
    GIT_CONFIG_GLOBAL:os.devNull, GIT_CONFIG_NOSYSTEM:"1", LC_ALL:"C", NO_COLOR:"1", LOREBIN_AGENT:"bench"
  }
  if (process.env.SystemRoot) env.SystemRoot = process.env.SystemRoot
  const calls = []
  function raw(bin, args, input) {
    const start = performance.now()
    const result = spawnSync(bin,args,{cwd,env,encoding:"utf8",input:input ?? "",maxBuffer:32*1024*1024,timeout:30000})
    const ms = performance.now()-start
    if (result.error) throw result.error
    calls.push({tool:path.basename(bin),operation:args[0],ms,bytes:Buffer.byteLength(result.stdout)})
    return result
  }
  function invoke(...args) {
    const {status,stdout,stderr} = raw(...args)
    assert.equal(status,0,JSON.stringify(args[1]).slice(0,200)+"\n"+stdout.slice(0,500)+stderr.slice(0,500))
    return JSON.parse(stdout)
  }
  const lorebin = (...args) => invoke(binary,[...args,"--json"]).result
  const read = (...args) => lorebin(...args,"--read-only")
  const context = query => invoke(prototype,["context",...(query===undefined ? [] : [typeof query === "string" ? query : JSON.stringify(query)])])
  const record = batch => invoke(prototype,["record"],JSON.stringify(batch))
  return {lorebin,read,record,context,raw,calls}
}

module.exports={sandbox,session,current,prototype,previous}
