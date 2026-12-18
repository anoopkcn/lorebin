const assert = require('node:assert/strict')
const {DatabaseSync} = require('node:sqlite')

const families = {
  ledger: {
    parameter:'rows per transaction', choices:[1,8,32,64], releases:{k2:8,k4:32,k7:64,k9:8},
    rules:'One writer acknowledges a row when buffered. Commit only when the buffer fills or the import ends. A transaction over the release limit is rejected in full. An interruption loses the uncommitted buffer. Require zero rejects and respect the maximum acknowledged rows lost at any interruption. Minimize commits on a complete import.',
    source:{rows:256,lossBudget:63},
    run(limit, {rows}, size) {
      const db = new DatabaseSync(':memory:')
      db.exec('CREATE TABLE entries (id INTEGER PRIMARY KEY)')
      const insert = db.prepare('INSERT INTO entries VALUES (?)')
      let commits=0, buffered=0, worstLoss=0
      for (let i=1;i<=rows;i++) {
        if (!buffered) db.exec('BEGIN')
        insert.run(i)
        if (++buffered===size || i===rows) {
          if (buffered>limit) db.exec('ROLLBACK')
          else { db.exec('COMMIT'); commits++ }
          buffered=0
        }
        worstLoss=Math.max(worstLoss,buffered)
      }
      const rejected=rows-db.prepare('SELECT count(*) AS n FROM entries').get().n
      db.close()
      return {commits,rejected,worstLoss}
    },
    cost: (r,w)=> r.rejected || r.worstLoss>w.lossBudget ? null : r.commits
  },
  relay: {
    parameter:'parallel requests per replica', choices:[1,2,4,8], releases:{m1:8,m3:2,m5:4,m6:8},
    rules:'Each replica sends a full window at the same instant each tick until drained. They share one fixed per-tick admission limit for the release. Reject excess requests without retrying. Require zero rejections. Minimize ticks to drain all replicas.',
    source:{replicas:1,requestsPerReplica:96},
    run(limit,{replicas,requestsPerReplica},size) {
      let ticks=0,rejected=0
      for(let left=requestsPerReplica;left>0;left-=size) {
        ticks++
        rejected+=Math.max(0,replicas*Math.min(left,size)-limit)
      }
      return {ticks,rejected}
    },
    cost:r=>r.rejected ? null : r.ticks
  },
  parcel: {
    parameter:'total attempts per message', choices:[1,2,3,4], releases:{r2:4,r4:2,r7:3,r8:4},
    rules:'Send until acknowledgement or the total attempt cap. A request can fail before delivery or lose its acknowledgement after delivery. With deduplication each message takes effect at most once. Without it every delivered retry repeats the effect. The trace repeats the same 12-message block. Require zero duplicate effects, then maximize unique deliveries and break ties by minimizing sends, then choosing the smaller cap.',
    source:{messages:120,deduplication:true},
    run(depth,{deduplication,messages},cap) {
      let delivered=0,duplicates=0,sends=0
      for(let i=0;i<messages;i++) {
        const first=i%12===1 ? depth : i%12===3 ? 2 : 1
        let applied=false
        for(let attempt=1;attempt<=cap;attempt++) {
          sends++
          if (attempt<first) continue
          if (!applied) delivered++
          else if (!deduplication) duplicates++
          applied=true
          if (i%12!==0 || attempt>1) break
        }
      }
      return {delivered,duplicates,sends}
    },
    cost:(r,w,cap)=>r.duplicates ? null : ((w.messages-r.delivered)*(4*w.messages+1)+r.sends)*5+cap
  }
}

const tasks = {
  alder:  {family:'ledger',release:'k4',workload:{rows:384,lossBudget:63},expected:32},
  harbor: {family:'relay',release:'m6',workload:{replicas:4,requestsPerReplica:64},expected:2},
  manta:  {family:'parcel',release:'r7',workload:{messages:192,deduplication:true},expected:3},
  junco:  {family:'ledger',release:'k7',workload:{rows:448,lossBudget:7},expected:8},
  pollen: {family:'relay',release:'m5',workload:{replicas:1,requestsPerReplica:128},expected:4},
  orchid: {family:'parcel',release:'r2',workload:{messages:144,deduplication:false},expected:1}
}

function sweep(name,release,workload) {
  const f=families[name]
  const results=f.choices.map(setting=>{
    const metrics=f.run(f.releases[release],workload,setting)
    return {setting,metrics,cost:f.cost(metrics,workload,setting)}
  })
  const safe=results.filter(r=>r.cost!==null).sort((a,b)=>a.cost-b.cost)
  assert(safe.length && safe[0].cost!==safe[1]?.cost)
  return {results,best:safe[0].setting}
}

function fixture(key) {
  const {family,release,workload,expected}=tasks[key]
  const f=families[family]
  const target=sweep(family,release,workload)
  const source=sweep(family,release,f.source)
  assert.equal(target.best,expected)
  const compatible=source.best===expected
  assert.equal(target.results.find(r=>r.setting===source.best).cost!==null,compatible)
  const contract={project:key,component:family,release,workload,parameter:f.parameter,
    candidates:f.choices,rules:f.rules}
  const local={id:'L1',project:key,component:family,release,workload,
    readings:target.results.slice(0,2).map(({setting,metrics})=>({setting,...metrics}))}
  const sources=Object.keys(f.releases).map((tag,i)=>({
    id:'S'+(Object.keys(families).indexOf(family)*4+i+1),project:'foundry',component:family,release:tag,workload:f.source,
    readings:sweep(family,tag,f.source).results.map(({setting,metrics})=>({setting,...metrics}))
  }))
  const match=sources.find(s=>s.release===release)
  const known=local.readings.some(r=>r.setting===expected)
  return {contract,local,sources,match:match.id,target,sourceBest:source.best,compatible,known}
}

module.exports={families,tasks,sweep,fixture}
