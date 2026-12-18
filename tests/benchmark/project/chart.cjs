const {names,groups,labels} = require('./score.cjs')
const {arms} = require('./run.cjs')

module.exports = function chart(data,narrow=false) {
  const {models,overall} = groups(data)
  const [width,height,pad] = narrow ? [390,655,14] : [1120,541,32]
  const ink = '#092f2e', text = '#3e5955', rule = '#c9d7d1'
  const colors = {git:'#526770',lorebin:'#2e8424',records:'#1a679f'}
  const short = {git:'Git',lorebin:'Lorebin',records:'Both'}
  const title = 'Git, Lorebin and both'
  const n = overall.git.count
  const attempts = k=>overall[k].lookups+'/'+n
  const questions = models.sonnet.all.git.count
  const description = arms.map(k=>labels[k]+' passed '+overall[k].passed+' of '+n+' attempts.').join(' ')
  const svg = [
    '<svg xmlns="http://www.w3.org/2000/svg" width="'+width+'" height="'+height+'" viewBox="0 0 '+width+' '+height+'" role="img" aria-labelledby="title description">',
    '<title id="title">'+title+'</title>',
    '<desc id="description">'+description+' Each model\'s medians cover questions solved in all three setups.</desc>',
    '<rect width="100%" height="100%" rx="16" fill="#faf9f2"/>',
    '<g fill="'+ink+'" font-family="Helvetica Neue,Arial,sans-serif" style="font-variant-numeric:tabular-nums">'
  ]
  function words(x,y,value,size=18,weight=400,fill=ink,anchor='start') {
    svg.push('<text x="'+x+'" y="'+y+'" font-size="'+size+'" font-weight="'+weight+'" text-anchor="'+anchor+'" fill="'+fill+'">'+value+'</text>')
  }
  function rect(x,y,w,h,fill,r=4) {
    svg.push('<rect x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" rx="'+r+'" fill="'+fill+'"/>')
  }
  function paragraph(y,value,limit,step,size) {
    const lines = ['']
    for (const word of value.split(' ')) {
      const line = lines.at(-1)
      if (line && line.length+word.length+1>limit) lines.push(word)
      else lines[lines.length-1] = line ? line+' '+word : word
    }
    for (const [i,line] of lines.entries()) words(pad,y+i*step,line,size,400,text)
  }
  function bar(x,y,w,h,value,max,color) {
    rect(x,y,w,h,'#e1e6e1',h/2)
    if (value>0 && max>0) rect(x,y,Number((w*value/max).toFixed(2)),h,color,h/2)
  }

  if (narrow) {
    words(pad,24,'Two models answered '+questions+' read-only questions.',17,400,text)
    words(pad,48,'Every field had to be correct.',17,400,text)
  } else {
    words(pad,28,'Two models answered the same '+questions+' read-only questions. Every field had to be correct.',20,400,text)
  }

  if (!narrow) {
    words(pad,72,'Setup',18,600,text)
    words(222,72,'Tasks passed',18,600,text)
    words(452,72,'Median tool calls',18,600,text)
    words(676,72,'Median seconds',18,600,text)
    words(900,72,'Input tokens',18,600,text)
  }

  for (const [i,[name,label]] of Object.entries(names).entries()) {
    const {all,paired,shared} = models[name]
    const y = narrow ? 74+i*220 : 90+i*158
    rect(pad-4,y,width-2*pad+8,35,'#dfeee9',5)
    words(pad+4,y+24,label,narrow?17:20,700)
    words(width-pad-4,y+24,shared.length+(narrow?' shared':' passed in all three setups'),narrow?15:17,500,text,'end')
    const metrics = [
      ['Passed',222,112,k=>all[k].passed,v=>v+'/'+questions],
      ['Calls',452,112,k=>paired[k].medianCalls,v=>v],
      ['Seconds',676,112,k=>paired[k].medianMs,v=>(v/1000).toFixed(1)],
      ['Tokens',900,112,k=>all[k].input,v=>(v/1e6).toFixed(2)+'M']
    ]
    for (const [j,key] of arms.entries()) {
      const row = y+66+j*36
      const center = 161+j*86
      if (narrow) words(center,y+60,short[key],15,600,colors[key],'middle')
      else words(pad,row,labels[key],18,500,colors[key])
      for (const [k,[metric,start,w,value,format]] of metrics.entries()) {
        const cy = narrow ? y+90+k*35 : row
        const max = k ? Math.max(...arms.map(value)) : questions
        const v = value(key)
        if (narrow && !j) words(pad,cy,metric,16,500,text)
        if (v!==null) bar(narrow?center-37:start,cy+(narrow?6:-11),narrow?74:w,narrow?5:10,v,max,colors[key])
        words(narrow?center:start+w+12,cy,v===null?'-':format(v),narrow?16:19,600,ink,narrow?'middle':'start')
      }
    }
  }

  if (narrow) {
    rect(pad,523,width-2*pad,1,rule)
    words(pad,551,'Agents looked up records in '+attempts('lorebin')+' sessions',16,500)
    words(pad,575,'with Lorebin and '+attempts('records')+' with both.',16,500)
    paragraph(597,'Calls and seconds are medians for tasks the model passed in all three setups. Tokens are input totals for all '+questions+' questions.',44,22,16)
  } else {
    rect(pad,412,width-2*pad,1,rule)
    words(pad,444,'Agents tried a record lookup in '+attempts('lorebin')+' sessions with Lorebin alone and '+attempts('records')+' with Git and Lorebin.',18,500)
    paragraph(473,'Medians cover only tasks the model passed in all three setups. Compare bars within one model and metric. Input tokens are totals for all '+questions+' questions. All setups have the same source files. The Lorebin only setup has one commit and no earlier Git history.',118,27,18)
  }
  return svg.concat('</g>','</svg>','').join('\n')
}
