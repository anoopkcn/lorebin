const {names} = require('../sessions/report.cjs')
const {compare} = require('./report.cjs')

module.exports = function chart(data,narrow=false) {
  const [width,height] = narrow ? [390,771] : [1080,676]
  const pad = narrow ? 12 : 32
  const ink = '#0c3636', muted = '#405b58', rule = '#c8d6d1'
  const colors = ['#546d72','#b5431d']
  const groups = Object.entries(names).map(([name,label])=>({label,rows:compare(data.runs[name].rows)}))
  const scores = [0,1].map(i=>groups.reduce((n,g)=>n+g.rows[i].all.passed,0))
  const count = groups.reduce((n,g)=>n+g.rows[0].all.count,0)
  const title = 'Git alone vs. Git with Lorebin'
  const svg = [
    '<svg xmlns="http://www.w3.org/2000/svg" width="'+width+'" height="'+height+'" viewBox="0 0 '+width+' '+height+'" role="img" aria-labelledby="title description">',
    '<title id="title">'+title+'</title>',
    '<desc id="description">Agents passed '+scores[0]+' of '+count+' tasks with Git alone and '+scores[1]+' of '+count+' with Lorebin. Tool calls and time cover tasks solved both ways within each model.</desc>',
    '<rect width="100%" height="100%" rx="14" fill="#faf9f2"/>',
    '<g font-family="Helvetica Neue,Arial,sans-serif" fill="'+ink+'" style="font-variant-numeric:tabular-nums">'
  ]
  function text(x,y,value,size=18,weight=400,fill=ink,anchor='start') {
    svg.push('<text x="'+x+'" y="'+y+'" font-size="'+size+'" font-weight="'+weight+'" fill="'+fill+'" text-anchor="'+anchor+'">'+value+'</text>')
  }
  function rect(x,y,w,h,fill,r=4) {
    svg.push('<rect x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" rx="'+r+'" fill="'+fill+'"/>')
  }
  const metrics = [
    ['Passed',243,134,r=>r.all.passed,r=>r.all.passed+'/'+r.all.count],
    ['Tool calls',486,177,r=>r.paired.calls,r=>r.paired.calls],
    ['Time',763,185,r=>r.paired.ms,r=>(r.paired.ms/1000).toFixed(1)+'s']
  ]
  if (narrow) {
    text(pad,36,title,26,700)
    text(pad,64,'24 sessions in the Lorebin repository.',17,400,muted)
    text(pad,88,'Two investigations and two code changes.',17,400,muted)
    text(pad,120,'Calls and time cover tasks passed both ways.',16,600)
  } else {
    text(pad,51,title,36,700)
    text(width-pad,48,'24 sessions',22,600,muted,'end')
    text(pad,87,'Three models each attempted two investigations and two code changes in the Lorebin repository.',21,400,muted)
    rect(pad,112,412,2,rule)
    rect(486,112,562,2,rule)
    text(pad,141,'All four tasks',19,600)
    text(486,141,'Totals on tasks both setups passed',19,600)
    text(pad,177,'Setup',18,500,muted)
    for (const [label,x] of metrics) text(x,177,label,18,500,muted)
  }
  for (const [i,{label,rows}] of groups.entries()) {
    const top = narrow ? 138+i*188 : 193+i*136
    rect(pad-5,top,width-2*pad+10,36,'#deeee9')
    text(pad,top+25,label,narrow ? 18 : 20,700)
    const n = rows[0].paired.count
    text(width-pad,top+24,n+(n===1?' shared task':' shared tasks'),narrow ? 15 : 17,500,muted,'end')
    for (const [j,row] of rows.entries()) {
      const color = colors[j]
      const center = 177+j*135
      const y = top+70+j*39
      if (narrow) text(center,top+61,row.setup,16,600,color,'middle')
      else text(pad,y,row.setup,19,600,color)
      for (const [k,[label,x,w,value,format]] of metrics.entries()) {
        const cy = narrow ? top+90+34*k : y
        if (narrow && !j) text(pad,cy,label,16,500,muted)
        const max = k ? Math.max(...rows.map(value)) : row.all.count
        const start = narrow ? center-49 : x
        const size = narrow ? 98 : w
        const bar = (width,fill)=>rect(start,cy+(narrow?5:-12),width,narrow?5:10,fill,3)
        if (!k || n) {
          bar(size,'#dfe5df')
          if (value(row)) bar((size*value(row)/max).toFixed(1),color)
        }
        text(narrow?center:x+w+10,cy,k && !n ? '-' : format(row),narrow?16:19,600,ink,narrow?'middle':'start')
      }
    }
  }
  if (narrow) {
    text(pad,722,'Each model tried each setup once per task.',16,400,muted)
    text(pad,747,'Compare bars within one model and metric.',16,400,muted)
  } else {
    rect(pad,603,width-2*pad,1,rule)
    text(pad,630,'Each model tried each setup once per task. The agents chose whether to look up records.',18,400,muted)
    text(pad,657,'Compare bars within one model and metric. Each scale starts at zero.',18,400,muted)
  }
  return svg.concat('</g>','</svg>','').join('\n')
}
