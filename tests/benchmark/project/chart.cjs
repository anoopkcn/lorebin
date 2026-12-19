const {names,groups,labels} = require('./score.cjs')
const {arms} = require('./run.cjs')

module.exports = function chart(data,narrow=false) {
  const {models,overall} = groups(data)
  const [width,height,pad] = narrow ? [390,419,14] : [680,406,24]
  const base = 15, small = 14, heading = 16
  const ink = '#092f2e', text = '#3e5955', rule = '#c9d7d1'
  const colors = {git:'#8c2f4d',lorebin:'#296da5',records:'#308242'}
  const short = {git:'Git',lorebin:'Lorebin',records:'Both'}
  const title = 'Git, Lorebin and both'
  const n = overall.git.count
  const questions = models.sonnet.all.git.count
  const description = arms.map(k=>labels[k]+' passed '+overall[k].passed+' of '+n+' attempts.').join(' ')
  const svg = [
    '<svg xmlns="http://www.w3.org/2000/svg" width="'+width+'" height="'+height+'" viewBox="0 0 '+width+' '+height+'" role="img" aria-labelledby="title description">',
    '<title id="title">'+title+'</title>',
    '<desc id="description">'+description+' Each model\'s medians cover questions solved in all three setups.</desc>',
    '<rect width="100%" height="100%" rx="16" fill="#faf9f2"/>',
    '<g fill="'+ink+'" font-family="Helvetica Neue,Arial,sans-serif" style="font-variant-numeric:tabular-nums">'
  ]
  function words(x,y,value,size=base,weight=400,fill=ink,anchor='start') {
    svg.push('<text x="'+x+'" y="'+y+'" font-size="'+size+'" font-weight="'+weight+'" text-anchor="'+anchor+'" fill="'+fill+'">'+value+'</text>')
  }
  function rect(x,y,w,h,fill,r=4) {
    svg.push('<rect x="'+x+'" y="'+y+'" width="'+w+'" height="'+h+'" rx="'+r+'" fill="'+fill+'"/>')
  }
  function bar(x,y,w,h,value,max,color) {
    rect(x,y,w,h,'#bfcdc7',0)
    if (value>0 && max>0) rect(x,y,Number((w*value/max).toFixed(2)),h,color,0)
  }

  if (!narrow) {
    words(pad,22,'Setup',small,600,text)
    words(128,22,'Tasks passed',small,600,text)
    words(260,22,'Median tool calls',small,600,text)
    words(392,22,'Median seconds',small,600,text)
    words(524,22,'Input token count',small,600,text)
  }

  for (const [i,[name,label]] of Object.entries(names).entries()) {
    const {all,paired,shared} = models[name]
    const y = narrow ? 10+i*206 : 36+i*196
    rect(pad-4,y,width-2*pad+8,30,'#dfeee9',5)
    words(pad+4,y+21,label,heading,700)
    words(width-pad-4,y+21,shared.length+(narrow?' shared':' passed in all three setups'),small,500,text,'end')
    const metrics = [
      ['Passed',128,68,k=>all[k].passed,v=>v+'/'+questions],
      ['Calls',260,68,k=>paired[k].medianCalls,v=>v],
      ['Seconds',392,68,k=>paired[k].medianMs,v=>(v/1000).toFixed(1)],
      ['Tokens',524,68,k=>all[k].input,v=>(v/1e6).toFixed(2)+'M']
    ]
    for (const [j,key] of arms.entries()) {
      const row = y+64+j*48
      if (!narrow && j) rect(pad,row-29,width-2*pad,1,rule,0)
      const center = 161+j*86
      if (narrow) words(center,y+54,short[key],small,600,colors[key],'middle')
      else words(pad,row,labels[key],base,500,colors[key])
      for (const [k,[metric,start,w,value,format]] of metrics.entries()) {
        const cy = narrow ? y+82+k*32 : row
        const max = k ? Math.max(...arms.map(value)) : questions
        const v = value(key)
        if (narrow && !j) words(pad,cy,metric,base,500,text)
        if (v!==null) bar(narrow?center-37:start,cy+(narrow?6:-10),narrow?74:w,narrow?5:10,v,max,colors[key])
        words(narrow?center:start+w+8,cy,v===null?'-':format(v),base,600,ink,narrow?'middle':'start')
      }
    }
  }

  return svg.concat('</g>','</svg>','').join('\n')
}
