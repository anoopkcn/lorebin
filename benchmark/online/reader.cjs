const assert = require('node:assert/strict')
const fs = require('node:fs')

async function answer({op, question, events, instruction}) {
  assert(op === 'answer' && Array.isArray(events), 'Use a controlled reader context')
  assert(process.env.OPENAI_API_KEY, 'Set OPENAI_API_KEY to run the optional reader')
  const response = await fetch('https://api.openai.com/v1/chat/completions', {
    signal: AbortSignal.timeout(30000),
    method: 'POST',
    headers: {Authorization:'Bearer ' + process.env.OPENAI_API_KEY, 'Content-Type':'application/json'},
    body: JSON.stringify({
      model: 'gpt-5.4-nano-2026-03-17',
      store: false,
      reasoning_effort: 'none',
      response_format: {type:'json_object'},
      max_completion_tokens: 160,
      messages: [
        {role:'system', content:instruction + ' Return only a JSON object with result and sources.'},
        {role:'user', content:JSON.stringify({question,events})}
      ]
    })
  })
  const data = await response.json()
  if (!response.ok) throw Error('Reader request failed (' + response.status + ', ' + data.error?.code + ')')
  const {result, sources, query} = JSON.parse(data.choices[0].message.content)
  const {prompt_tokens:input, completion_tokens:output, prompt_tokens_details} = data.usage
  return {result, sources, query, usage:{input, cached:prompt_tokens_details?.cached_tokens ?? 0, output}}
}

if (require.main === module) answer(JSON.parse(fs.readFileSync(0,'utf8'))).then(reply => console.log(JSON.stringify(reply)))
module.exports = answer
