const fs=require('node:fs')
const path=require('node:path')
const {guides}=require('./run.cjs')

const restriction=[
  'This shell permits one direct ./lb invocation per Bash call. Start the command with ./lb.',
  'Use separate Bash calls, even for several reads. Loops, shell variables, substitutions,',
  'pipes, redirection, chained commands, and other programs such as echo, grep or jq are blocked.',
  'If a call is denied, retry as a single direct ./lb invocation.'
].join(' ')+'\n\n'

if(require.main===module){
  const dir=process.argv[2]
  fs.mkdirSync(dir)
  for(const [name,text] of Object.entries(guides())){
    fs.writeFileSync(path.join(dir,name+'.md'),restriction+text,{flag:'wx'})
  }
}
module.exports={restriction}
