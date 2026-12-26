const assert = require('node:assert/strict')
const fs = require('node:fs')
const http = require('node:http')
const os = require('node:os')
const path = require('node:path')
const {spawn} = require('node:child_process')

const limit = 8
const unused = ['shell_tool','unified_exec','apps','plugins','hooks','multi_agent','goals','image_generation','view_image','browser_use','computer_use','tool_suggest','sleep_tool','shell_snapshot','worktrees']

function serve(tools,call) {
  const handle = ({method,params}) => {
    if (method === 'initialize') return {protocolVersion:params.protocolVersion,capabilities:{tools:{}},serverInfo:{name:'bench',version:'1'}}
    if (method === 'tools/list') return {tools:tools.map(({function:{name,description,parameters}})=>({name,description,inputSchema:parameters}))}
    if (method === 'tools/call') return {content:[{type:'text',text:call(params.name,params.arguments ?? {})}]}
    return {}
  }
  const server = http.createServer(async (req,res)=>{
    if (req.method !== 'POST') return res.writeHead(405).end()
    let body = ''
    for await (const chunk of req) body += chunk
    const message = JSON.parse(body)
    if (message.id === undefined) return res.writeHead(202).end()
    res.writeHead(200,{'content-type':'application/json'}).end(JSON.stringify({jsonrpc:'2.0',id:message.id,result:handle(message)}))
  })
  return new Promise(resolve=>server.listen(0,'127.0.0.1',()=>resolve(server)))
}

function run(command,args,cwd,prompt) {
  return new Promise((resolve,reject)=>{
    const env = Object.fromEntries(Object.entries(process.env).filter(([name])=>!/^(ANTHROPIC|CLAUDE|CODEX|OPENAI)/.test(name)))
    const child = spawn(command,args,{cwd,env:{...env,CLAUDE_CODE_DISABLE_AUTO_MEMORY:'1',ENABLE_TOOL_SEARCH:'false'},stdio:['pipe','pipe','pipe'],timeout:300000})
    let stdout = '', stderr = ''
    child.stdout.on('data',chunk=>stdout += chunk)
    child.stderr.on('data',chunk=>stderr += chunk)
    child.on('error',reject)
    child.on('close',status=>resolve({status,stderr,events:stdout.split('\n').filter(line=>line.startsWith('{')).map(line=>JSON.parse(line))}))
    child.stdin.end(prompt)
  })
}

const agents = {
  async codex({model,effort,system,url,cwd,prompt}) {
    const settings = {
      developer_instructions:system,web_search:'disabled',approval_policy:'never',project_doc_max_bytes:0,
      'mcp_servers.bench.url':url,'mcp_servers.bench.default_tools_approval_mode':'approve'
    }
    const {status,stderr,events} = await run('codex',['exec','-m',model,'--effort',effort,'--ignore-user-config','--ignore-rules','--ephemeral','--no-subagents','--skip-git-repo-check','-s','read-only','--json',
      ...unused.flatMap(name=>['--disable',name]),
      ...Object.entries(settings).flatMap(([key,value])=>['-c',key+'='+JSON.stringify(value)]),'-'],cwd,prompt)
    const done = events.findLast(e=>e.type === 'turn.completed')
    assert(status === 0 && done,'Codex failed: '+(events.findLast(e=>e.type === 'error' || e.type === 'turn.failed')?.message ?? stderr).slice(0,400))
    const items = events.filter(e=>e.type === 'item.completed').map(e=>e.item)
    const {input_tokens:input,cached_input_tokens:cached,output_tokens:output} = done.usage
    return {
      final:items.findLast(i=>i.type === 'agent_message')?.text ?? '',usage:{input,cached,output,initial:0},
      outside:items.filter(i=>!['agent_message','reasoning','error'].includes(i.type) && i.server !== 'bench' && i.tool !== 'exec').map(i=>JSON.stringify(i).slice(0,300))
    }
  },
  async claude({model,effort,system,url,cwd,prompt}) {
    const {status,stderr,events} = await run('claude',['-p','--model',model,'--effort',effort,'--tools','','--strict-mcp-config','--mcp-config',JSON.stringify({mcpServers:{bench:{type:'http',url}}}),
      '--allowedTools','mcp__bench','--setting-sources','','--disable-slash-commands','--no-session-persistence','--append-system-prompt',system,'--output-format','stream-json','--verbose'],cwd,prompt)
    const start = events.find(e=>e.type === 'system' && e.subtype === 'init')
    const done = events.findLast(e=>e.type === 'result')
    assert(status === 0 && done && !done.is_error,'Claude failed: '+(done?.result ?? stderr).slice(0,400))
    assert(!start.apiKeySource || start.apiKeySource === 'none','Claude used an API key')
    const {input_tokens,cache_read_input_tokens:cached,cache_creation_input_tokens,output_tokens:output} = done.usage
    return {
      final:done.result,usage:{input:input_tokens+cached+cache_creation_input_tokens,cached,output,initial:0},
      outside:events.filter(e=>e.type === 'assistant').flatMap(e=>e.message.content).filter(c=>c.type === 'tool_use' && !c.name.startsWith('mcp__bench__')).map(c=>c.name)
    }
  }
}

async function trial(job,{instruction,tools,action,open,effort}) {
  const {guide,...meta} = job
  const [agent,model] = job.model.split('/')
  const scene = open(job.id)
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(),'lorebin-agent-'))
  let calls = 0
  const server = await serve(tools,(name,args)=>{
    if (++calls > limit) return 'No tool calls left. Give your final answer.'
    scene.step(action(name,args))
    const {output,status} = scene.events.at(-1)
    return JSON.stringify({status,output})
  })
  try {
    const url = `http://127.0.0.1:${server.address().port}/`
    const {final,usage,outside} = await agents[agent]({model,effort,system:instruction+'\n'+guide,url,cwd,prompt:job.prompt})
    scene.step(['done',final])
    return {...meta,effort,usage,overLimit:Math.max(0,calls-limit),outside,...scene.score()}
  } finally {
    server.close()
    scene.clean()
    fs.rmSync(cwd,{recursive:true,force:true})
  }
}

module.exports = {trial,agents:Object.keys(agents)}
