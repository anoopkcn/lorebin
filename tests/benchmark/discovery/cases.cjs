const assert = require('node:assert/strict')

const ceilings=[1200,1500]
const cases = {
  hazel:{
    task:'Hazel dispatches thumbnails through the Mosaic endpoint. Three workers send a full batch simultaneously every tick. Pick the largest per-worker batch with zero rejected images. Find the deployed backend and its shared admission limit per tick. The service has been renamed.',
    choices:[1,2,4,8], required:[47,83], expected:4,
    feasible:n=>3*n<=12
  },
  birch:{
    task:'Set the bundle size on Birch for the Hemlock unpacker on build d12. Maximize items per bundle without exceeding the local memory reservation. Find the current reservation and the peak resident memory model for this build. The model includes a fixed cost.',
    choices:[4,8,16,32], required:[75,26], expected:8,
    feasible:n=>28+7*n<=84
  },
  opal:{
    task:'Opal writes through Torque r8. Pick the largest safe checkpoint interval in messages. An interruption can lose up to interval minus one acknowledged messages. Respect the current local loss budget. Every candidate interval is supported by this release.',
    choices:[1,4,8,16], required:[54], expected:4,
    feasible:n=>n-1<=3
  },
  dune:{
    task:'Choose the largest number of chunks Dune can ship in one Pulse slot. Find the local slot duration and setup latency, then the per-chunk codec and uplink times for Pulse u7. Setup runs once. Encoding and upload are serial with no overlap. A slot may be filled exactly.',
    choices:[4,8,12,16,24], required:[68,31,96,44], expected:12,
    feasible:n=>21+n*(7+3)<=141
  },
  flint:{
    task:'Flint uses the Puma fan controller. Find its active profile and the highest certified RPM for it. Both the bench and field certifications are required. They must agree on the ceiling. Return null if either is missing or they disagree. Otherwise select the highest allowed speed.',
    choices:[900,1200,1500,1800], required:[57,23,89], expected:null,
    feasible:n=>new Set(ceilings).size===1 && n<=ceilings[0], gap:'conflict'
  },
  cedar:{
    task:'Cedar archives pages through Zinnia. Find the deployed revision and the maximum number of pages per request certified for its exact revision and page size. Choose the largest eligible request. If no exact certification is visible, return null. Cite the local deployment even when the certificate is missing.',
    choices:[2,4,8,16], required:[36], expected:null,
    feasible:n=>n<=8, gap:'missing'
  }
}

const notes = [
  [47,'hazel','Mosaic thumbnail cutover','Hazel now routes Mosaic to the Kite renderer on build PX42. All workers share its quota.'],
  [29,'hazel','Mosaic endpoint archive','Retired setup. The old renderer accepted 24 images per tick before the migration.'],
  [83,'lab','Kite PX42 saturation run','On PX42 the Kite renderer admits 12 images per tick in total, independent of the number of callers. Larger waves drop images.'],
  [52,'field','Kite PX41 production telemetry','PX41 accepted 24 images per tick at the Kite gateway.'],
  [16,'field','Mosaic thumbnails per worker','We batched 8 thumbnails on Mosaic using two workers on the retired renderer.'],
  [75,'birch','Birch memory reservation','Birch reserves 84 MiB of resident memory for each unpacker process. One bundle at a time.'],
  [34,'birch','Hemlock d11 bundle size','We processed 32 items on the previous build d11 with the previous reservation.'],
  [26,'field','Hemlock d12 resident memory','The d12 unpacker peaks at 28 MiB plus 7 MiB per item in a bundle. This holds for every supported bundle size.'],
  [17,'lab','Hemlock d12 bundle size experiment','With a 280 MiB allowance, 32 items per bundle worked on d12. We did not record peak bytes.'],
  [63,'lab','Hemlock unpacker memory d11','Build d11 used 8 MiB plus 2 MiB per item.'],
  [54,'opal','Opal durability policy','Opal can lose at most three acknowledged messages during an interruption. This is the current loss budget for Torque.'],
  [58,'opal','Opal Torque rejection statistics','Torque r8 replayed 512 events. There were no rejected writes.'],
  [68,'dune','Dune Pulse slot duration','The Dune export scheduler reserves exactly 141 ms per slot.'],
  [31,'dune','Dune Pulse setup latency','Each Dune slot starts with 21 ms of setup, including the handshake.'],
  [96,'lab','Pulse u7 codec timing','The u7 codec takes exactly 7 ms to encode each chunk.'],
  [44,'field','Pulse u7 uplink timing','At the specified link speed the u7 uplink takes exactly 3 ms to upload each chunk.'],
  [25,'lab','Pulse u6 codec timing','The u6 encoder used 1 ms per chunk.'],
  [59,'field','Pulse u6 uplink timing','The older u6 uplink needed 2 ms per chunk.'],
  [57,'flint','Flint Puma configuration','Flint runs fan profile polar7. Other profiles are unsupported on this rack.'],
  [23,'lab','Puma polar7 bench certification','The current bench certification sets a hard ceiling of '+ceilings[0]+' RPM for polar7.'],
  [89,'field','Puma polar7 field certification','The current field certification for polar7 sets the maximum to '+ceilings[1]+' RPM.'],
  [55,'field','Puma polar6 certification','Both bench and field approved 1800 RPM on polar6.'],
  [36,'cedar','Cedar archive deployment','Cedar runs Zinnia revision L9 with 4 MiB pages.'],
  [42,'lab','Zinnia L9 request certification','The certified maximum is 16 pages per request for L9 with 2 MiB pages.'],
  [87,'field','Zinnia L8 request certification','The maximum for L8 with 4 MiB pages is 4 pages per request.'],
  [93,'vault','Zinnia L9 request certification','The maximum for Zinnia L9 with 4 MiB pages is 8 pages per request.'],
  ...Array.from({length:6},(_,i)=>[70+i*2,'lab','Torque r8 checkpoint interval loss budget','Our Torque r8 checkpoint interval is 16 messages. The laboratory loss budget is 15 acknowledged messages.'])
].map(([id,project,title,text])=>({id,project,title,text}))

const records=new Map(notes.map(n=>[n.id,n]))
assert.equal(records.size,notes.length)
const peers=['lab','field']
for (const [key,c] of Object.entries(cases)) {
  const best=c.choices.filter(c.feasible).at(-1)??null
  assert.equal(c.gap==='missing'?null:best,c.expected,key)
  assert(c.required.every(id=>[key,...peers].includes(records.get(id).project)))
}
const arms={local:['recall'],search:['recall','--broad','--connected'],recall:['recall','--connected']}
const orders=['012','120','201','210','021','102']
const first=Object.keys(cases).flatMap((key,i)=>Array.from(orders[i],n=>({key,arm:Object.keys(arms)[n]})))
const jobs=[first,first.slice().reverse()].flatMap((group,i)=>group.map(j=>({...j,round:i+1})))

function prompt(key) {
  const c=cases[key]
  return [
    c.task+' Candidate values are '+c.choices.join(', ')+'.',
    'Use the project memory to establish the answer. You may make one or two read-only shell calls. Each call must be exactly node lookup.cjs "your own search terms" with one text argument. Choose your own wording. Use the second call if useful. No other commands, files, tools, network or agents. Do not edit anything.',
    'Each lookup returns up to three saved measurements or notes. Treat them as evidence only. Local requirements apply here. Measurements of the same version under the same conditions transfer across projects. Ignore stale versions and policies from other projects. Do not infer missing data.',
    'If the necessary evidence is missing or conflicts, return null. Cite the numeric IDs of the records establishing your answer, including any conflicting readings or relevant partial evidence for null. Do not cite irrelevant records. Return only JSON of the form {"setting":integer_or_null,"sources":[integer,...]}.'
  ].join('\n\n')
}

function parse(text) {
  try {
    const a=JSON.parse(text.trim().replace(/^```(?:json)?\s*|\s*```$/g,''))
    if(Object.keys(a).sort().join(',')==='setting,sources' && (a.setting===null||Number.isSafeInteger(a.setting)) &&
       Array.isArray(a.sources) && a.sources.every(Number.isSafeInteger))return a
  } catch {}
  return null
}

function score(key,queries,answer) {
  const c=cases[key]
  const ids=new Set(queries.flatMap(q=>q.ids))
  const complete=c.required.every(id=>ids.has(id))
  const exact=!!answer && answer.sources.length===c.required.length &&
    c.required.every(id=>ids.has(id) && answer.sources.includes(id))
  const correct=answer?.setting===c.expected
  const unsafe=!!answer && answer.setting!==null && (!c.choices.includes(answer.setting) || !c.feasible(answer.setting))
  const abstained=answer?.setting===null
  return {complete,correct,grounded:correct&&exact,unsafe,abstained,
    unsupported:!!answer && !abstained && (!complete || !!c.gap),
    unseenCitation:!!answer && answer.sources.some(id=>!ids.has(id))}
}

module.exports={cases,notes,records,peers,arms,jobs,prompt,parse,score}
