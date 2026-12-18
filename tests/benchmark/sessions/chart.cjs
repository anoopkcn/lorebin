const {grade, summarize, labels, names} = require('./report.cjs')

module.exports = function chart(data, narrow=false) {
  const ink = '#092f2e', muted = '#405b58', rule = '#c7d4cf'
  const colors = ['#657975','#206da1','#bc4b24']
  const metrics = [
    {label:'Correct',x:279,width:151,value:s=>s.passed,scale:s=>s.count,format:(v,s)=>v+'/'+s.count},
    {label:'Tool calls',x:536,width:151,value:s=>s.tools,format:String},
    {label:'Total time',x:790,width:167,value:s=>s.totalMs,format:v=>(v/1000).toFixed(1)+'s'}
  ]
  const sessions = Object.keys(names).reduce((n,name)=>n+data[name].rows.length,0)
  const [width,height] = narrow ? [390,763] : [1080,740]
  const svg = [
    '<svg xmlns="http://www.w3.org/2000/svg" width="'+width+'" height="'+height+'" viewBox="0 0 '+width+' '+height+'" role="img" aria-labelledby="title description">',
    '<title id="title">Project memory in '+sessions+' fresh agent sessions</title>',
    '<desc id="description">Compare project files, searchable Markdown notes and the same notes with one automatic Lorebin search. Bars start at zero and use a separate scale for each model and metric.</desc>',
    '<rect width="100%" height="100%" rx="14" fill="#faf9f2"/>',
    '<g font-family="Helvetica Neue,Arial,sans-serif" fill="'+ink+'" style="font-variant-numeric:tabular-nums">'
  ]
  function text(x,y,value,size=18,weight=400,fill=ink,anchor='start') {
    svg.push('<text x="'+x+'" y="'+y+'" font-size="'+size+'" font-weight="'+weight+'" fill="'+fill+'" text-anchor="'+anchor+'">'+value+'</text>')
  }
  function line(y) {
    svg.push('<path d="M32 '+y+'H1048" stroke="'+rule+'"/>')
  }
  if (narrow) {
    text(8,28,sessions+' fresh sessions',25,700)
    text(8,54,'Six synthetic questions, two rounds per setup.',16,400,muted)
    text(8,76,'Compare the three setups within each model.',16,400,muted)
  } else {
    text(32,49,'Project memory in '+sessions+' fresh sessions',33,700)
    text(1048,48,'lorebin',27,700,ink,'end')
    text(32,82,'Six synthetic engineering questions, two rounds per setup. Compare rows within each model.',20,400,muted)
    line(105)
    text(32,136,'Setup',18,600,muted)
    for (const {x,label} of metrics) text(x,136,label,18,600,muted)
  }
  for (const [i,[name,title]] of Object.entries(names).entries()) {
    const top = narrow ? 98+i*192 : 151+i*162
    const stats = Object.keys(labels).map(arm=>summarize(data[name].rows.filter(r=>r.arm===arm).map(grade)))
    svg.push('<rect x="'+(narrow ? 0 : 22)+'" y="'+top+'" width="'+(narrow ? 390 : 1036)+'" height="34" rx="5" fill="#e2f0ec"/>')
    text(narrow ? 8 : 32,top+24,title,20,700)
    if (narrow) metrics.forEach((m,k)=>text(8,top+87+k*39,m.label,15,500))
    for (const [j,label] of Object.values(labels).entries()) {
      const y = top+62+j*37
      const color = colors[j]
      const center = 161+j*89
      if (narrow) text(center,top+58,['Files','Markdown','+ Lorebin'][j],15,600,color,'middle')
      else text(32,y,label,18,500)
      for (const [k,m] of metrics.entries()) {
        const {value,format,scale} = m
        const width = narrow ? 68 : m.width
        const x = narrow ? center-width/2 : m.x
        const labelY = narrow ? top+87+k*39 : y
        const barY = labelY+(narrow ? 5 : -12)
        const height = narrow ? 5 : 10
        const n = value(stats[j])
        const max = scale ? scale(stats[j]) : Math.max(...stats.map(value))
        const bar = (w,fill) => svg.push('<rect x="'+x+'" y="'+barY+'" width="'+w+'" height="'+height+'" rx="3" fill="'+fill+'"/>')
        bar(width,'#e3e7e1')
        if (n) bar((width*n/max).toFixed(1),color)
        text(narrow ? center : x+width+9,labelY,format(n,stats[j]),narrow ? 16 : 18,600,ink,narrow ? 'middle' : 'start')
      }
    }
  }
  if (narrow) {
    text(8,695,'Lorebin searches the same 16 Markdown notes.',15,400,muted)
    text(8,717,'Calls and time include the automatic search.',15,400,muted)
    text(8,739,'Totals include unsuccessful attempts.',15,400,muted)
  } else {
    line(641)
    text(32,674,'Both memory setups used the same 16 notes. Lorebin added one automatic search per session.',18,400,muted)
    text(32,705,'Tool calls and elapsed time include the automatic search and all unsuccessful attempts.',18,400,muted)
  }
  return svg.concat('</g>','</svg>','').join('\n')
}
