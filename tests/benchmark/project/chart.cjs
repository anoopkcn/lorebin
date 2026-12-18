const {names,groups,labels} = require('./score.cjs')
const {arms} = require('./run.cjs')

module.exports = function chart(data,narrow=false) {
  const {models,overall,sections} = groups(data)
  const [width,height,pad] = narrow ? [390,844,14] : [1120,800,32]
  const ink = '#092f2e', text = '#3e5955', rule = '#c9d7d1'
  const colors = {git:'#526770',records:'#1a679f',guide:'#a63f1c'}
  const short = {git:'Git',records:'+ Lorebin',guide:'+ Guide'}
  const title = 'Git with and without Lorebin'
  const types = {review:'Diff reviews',investigation:'Investigations',measurement:narrow?'Measurements':'Past measurements',uncertainty:'Missing values'}
  const shade = ['#e7ecec','#e1eef6','#f6e5da']
  const n = overall.git.count, sessions = n*arms.length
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
  function bar(x,y,w,h,value,max,color) {
    rect(x,y,w,h,'#e1e6e1',h/2)
    if (value>0 && max>0) rect(x,y,Number((w*value/max).toFixed(2)),h,color,h/2)
  }

  if (narrow) {
    words(pad,38,title,26,700)
    words(pad,66,questions+' questions in the Lorebin repository.',17,400,text)
    words(pad,90,'Two models, '+sessions+' read-only sessions.',17,400,text)
    words(pad,128,'Tasks passed across models',18,600)
    words(pad,157,'Questions',15,500,text)
    words(pad,191,'Overall',17,700)
    for (const [i,label] of Object.values(types).entries()) words(pad,222+28*i,label,15,400,text)
  } else {
    words(pad,52,title,36,700)
    words(width-pad,48,sessions+' sessions',21,600,text,'end')
    words(pad,86,'Two models answered the same '+questions+' read-only questions about Lorebin. Every field had to be correct.',20,400,text)
  }

  for (const [j,key] of arms.entries()) {
    const x = pad+358*j
    const w = 340
    const center = 161+j*86
    if (narrow) {
      words(center,157,short[key],15,600,colors[key],'middle')
      rect(center-40,166,80,36,shade[j],6)
      words(center,191,overall[key].passed+'/'+n,19,700,ink,'middle')
    } else {
      rect(x,110,w,197,shade[j],8)
      words(x+16,141,labels[key],18,600,colors[key])
      words(x+16,170,'Tasks passed',17,400,text)
      words(x+w-16,160,overall[key].passed+' / '+n,29,700,ink,'end')
      rect(x+16,183,w-32,1,rule)
    }
    for (const [i,[category,label]] of Object.entries(types).entries()) {
      const {passed,count} = sections[category][key]
      if (narrow) words(center,222+28*i,passed+'/'+count,16,500,ink,'middle')
      else {
        words(x+16,209+26*i,label,17,400,text)
        words(x+w-16,209+26*i,passed+' / '+count,17,600,ink,'end')
      }
    }
  }

  if (!narrow) {
    words(pad,350,'Setup',18,600,text)
    words(293,350,'Tasks passed',18,600,text)
    words(565,350,'Median tool calls',18,600,text)
    words(828,350,'Median seconds',18,600,text)
  }

  for (const [i,[name,label]] of Object.entries(names).entries()) {
    const {all,paired,shared} = models[name]
    const y = narrow ? 346+i*185 : 368+i*158
    rect(pad-4,y,width-2*pad+8,35,'#dfeee9',5)
    words(pad+4,y+24,label,narrow?17:20,700)
    words(width-pad-4,y+24,shared.length+(narrow?' shared':' passed in all three setups'),narrow?15:17,500,text,'end')
    const metrics = [
      ['Passed',293,157,k=>all[k].passed,v=>v+'/'+questions],
      ['Calls',565,157,k=>paired[k].medianCalls,v=>v],
      ['Seconds',828,162,k=>paired[k].medianMs,v=>(v/1000).toFixed(1)]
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
    rect(pad,725,width-2*pad,1,rule)
    words(pad,753,'Agents tried a lookup in '+attempts('records')+' sessions',16,500)
    words(pad,777,'with Lorebin and '+attempts('guide')+' with the guide.',16,500)
    words(pad,799,'Calls and seconds are medians for tasks',16,400,text)
    words(pad,821,'the model passed in all three setups.',16,400,text)
  } else {
    rect(pad,690,width-2*pad,1,rule)
    words(pad,722,'Agents tried a record lookup in '+attempts('records')+' sessions with Lorebin and '+attempts('guide')+' when the prompt included the guide.',18,500)
    words(pad,751,'Medians cover only tasks the model passed in all three setups. Compare bars within one model and metric.',18,400,text)
    words(pad,778,'All setups started from the same revision and Git history. The guide is an excerpt from the Lorebin skill.',18,400,text)
  }
  return svg.concat('</g>','</svg>','').join('\n')
}
