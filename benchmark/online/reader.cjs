const assert = require('node:assert/strict')
const fs = require('node:fs')

const model = 'gpt-5.4-nano-2026-03-17'

async function chat(request) {
  assert(process.env.OPENAI_API_KEY, 'Set OPENAI_API_KEY to run the optional reader')
  const response = await fetch('https://api.openai.com/v1/chat/completions', {
    signal: AbortSignal.timeout(30000),
    method: 'POST',
    headers: {Authorization:'Bearer ' + process.env.OPENAI_API_KEY, 'Content-Type':'application/json'},
    body: JSON.stringify({
      ...request,
      store: false,
      reasoning_effort: 'none'
    })
  })
  const data = await response.json()
  if (!response.ok) throw Error('Reader request failed (' + response.status + ', ' + data.error?.code + ')')
  const {prompt_tokens:input, completion_tokens:output, prompt_tokens_details} = data.usage
  return {choice:data.choices[0],usage:{input,cached:prompt_tokens_details?.cached_tokens ?? 0,output}}
}

async function answer({op, question, events, instruction}, format = {type:'json_object'}) {
  assert(op === 'answer' && Array.isArray(events), 'Use a controlled reader context')
  const {choice,usage} = await chat({
    model, response_format:format, max_completion_tokens:160,
    messages:[
      {role:'system', content:instruction + ' Return only a JSON object with result and sources.'},
      {role:'user', content:JSON.stringify({question,events})}
    ]
  })
  const {result, sources, query} = format.type === 'json_schema' && choice.finish_reason !== 'stop'
    ? {result:null} : JSON.parse(choice.message.content)
  return {result, sources, query, usage}
}

if (require.main === module) answer(JSON.parse(fs.readFileSync(0,'utf8'))).then(reply => console.log(JSON.stringify(reply)))
module.exports = answer
module.exports.model = model
module.exports.chat = chat
