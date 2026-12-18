const fs = require('node:fs')
const path = require('node:path')
const {spawnSync} = require('node:child_process')

const models = {
  sonnet: ['claude', 'claude-sonnet-5-5'],
  terra: ['codex', 'gpt-6.1-terra'],
  blablador: ['pi', 'alias-large']
}

function options(name, dir, env) {
  const [,model] = models[name]
  if (name === 'sonnet') return ['--model',model,'--effort','medium','--restricted','--strict-mcp-config',
    '--no-session-persistence','--disable-slash-commands','--tools','Read,Grep,Glob','--allowedTools','Read,Grep,Glob',
    '--permission-mode','dontAsk','--max-turns','14','--output-format','stream-json','--verbose','-p']
  if (name === 'terra') {
    env.CODEX_HOME ||= path.join(env.HOME, '.codex')
    env.HOME = dir
    delete env.CODEX_THREAD_ID
    delete env.CODEX_SESSION_ID
    return ['exec','--model',model,'-c','model_reasoning_effort="medium"','--ephemeral','--ignore-user-config',
      '--sandbox','read-only','--skip-git-repo-check','--disable','plugins','--disable','shell_snapshot',
      '-c','web_search="disabled"','-c','project_doc_max_bytes=0','--json']
  }
  env.PI_CODING_AGENT_DIR = path.join(dir,'pi')
  fs.mkdirSync(env.PI_CODING_AGENT_DIR)
  const provider = {baseUrl:'https://api.blablador.fz-juelich.de/v1', api:'openai-completions',
    apiKey:env.BLABLADOR_API_TOKEN ? '$BLABLADOR_API_TOKEN' : '$BLABLADOR_API_KEY', models:[{id:model}]}
  fs.writeFileSync(path.join(env.PI_CODING_AGENT_DIR,'models.json'), JSON.stringify({providers:{blablador:provider}}))
  return ['--provider','blablador','--model',model,'--mode','json','--no-session','--no-extensions','--no-mcp',
    '--no-skills','--no-prompt-templates','--no-context-files','--no-approve','--offline','--tools','read,grep,find,ls','-p']
}

function decode(name, events) {
  const ofType = type => events.filter(e => e.type === type)
  if (name === 'terra') {
    const items = ofType('item.completed').map(e => e.item)
    const calls = items.filter(i => i.type === 'command_execution').length
    const answer = items.filter(i => i.type === 'agent_message' && i.phase !== 'commentary').at(-1)?.text
    const usage = ofType('turn.completed').at(-1)?.usage
    return {answer, calls, input:usage?.input_tokens, cached:usage?.cached_input_tokens, output:usage?.output_tokens}
  }
  if (name === 'sonnet') {
    const calls = ofType('assistant').flatMap(e => e.message.content).filter(c => c.type === 'tool_use').length
    const result = ofType('result').at(-1)
    if (!result) return {calls}
    const usage = result.usage
    const cached = usage.cache_read_input_tokens
    const written = usage.cache_creation_input_tokens
    return {answer:result.result, calls, cached, written, input:usage.input_tokens + cached + written,
      output:usage.output_tokens, usd:result.total_cost_usd, limit:result.subtype === 'error_max_turns',
      error:result.is_error || !Object.hasOwn(result.modelUsage, models.sonnet[1])}
  }
  const messages = ofType('message_end').map(e => e.message).filter(m => m.role === 'assistant')
  const last = messages.at(-1)
  const sum = key => messages.reduce((total,m) => total + m.usage[key], 0)
  const cached = sum('cacheRead'), written = sum('cacheWrite')
  return {calls:ofType('tool_execution_start').length, cached, written, input:sum('input') + cached + written,
    output:sum('output'), error:!last || last.stopReason === 'error' || last.model !== models.blablador[1],
    answer:last?.content.filter(c => c.type === 'text').map(c => c.text).join('')}
}

function request(name, dir, prompt) {
  const env = {...process.env, XDG_DATA_HOME:path.join(dir,'data'), TMPDIR:path.join(dir,'tmp')}
  fs.mkdirSync(env.TMPDIR)
  const args = options(name,dir,env)
  const result = spawnSync('timeout',['-k','5','120',models[name][0],...args,prompt],
    {env,cwd:path.join(dir,'project'),encoding:'utf8',maxBuffer:32*1024*1024})
  if (result.error) throw result.error
  fs.writeFileSync(path.join(dir,'events.jsonl'),result.stdout)
  fs.writeFileSync(path.join(dir,'stderr'),result.stderr)
  const timedOut = result.status === 124 || result.status === 137
  const lines = result.stdout.split('\n')
  if (timedOut) lines.pop()
  const {answer, error, limit, calls, ...usage} = decode(name,lines.filter(Boolean).map(JSON.parse))
  if (timedOut || limit) return {calls, status:'timeout'}
  if (result.status !== 0 || error || !usage.input || !Number.isSafeInteger(usage.output)) {
    throw new Error('Client failed. Check private logs in ' + dir)
  }
  return {calls, status:'ok', answer, ...usage}
}

module.exports = {models, request, decode, options}
