#!/usr/bin/env node
const fs=require('node:fs')
const path=require('node:path')
const {spawnSync}=require('node:child_process')
const args=process.argv.slice(2)
const allowed=new Set(['--help','--version','recall','search','resolve','show','list','claim','report','finish','reopen',
  'add','edit','link','unlink','draft','remove','timeline','doctor','review','accept','dismiss','policy','project'])
const forbidden=new Set(['--root','--agent','--edit','--input','--stdin','--editor'])
const blocked=!allowed.has(args[0]) || args.some(a=>forbidden.has(a.split('=')[0])) ||
  (args[0]==='project' && args.slice(1).some(a=>!['--connections','--list','--status','--json','--help'].includes(a))) ||
  (args[0]==='policy' && args.slice(1).some(a=>!['--json','--help'].includes(a))) ||
  (args[0]==='add' && args.some(a=>a.split('=')[0]==='--to'))
const env={HOME:__dirname,XDG_DATA_HOME:path.join(__dirname,'data'),LOREBIN_AGENT:'violet',PATH:'/usr/bin:/bin'}
const result=blocked ? {status:2,stderr:'Unavailable in this isolated benchmark.\n'} :
  spawnSync(path.join(__dirname,'bin'),['--root',path.join(__dirname,'store'),...args],{env,encoding:'utf8',timeout:15000})
const code=result.status ?? 1
fs.appendFileSync(path.join(__dirname,'trace'),JSON.stringify({args,code,blocked})+'\n')
process.stdout.write(result.stdout||'')
process.stderr.write(result.stderr||'')
process.exitCode=code
