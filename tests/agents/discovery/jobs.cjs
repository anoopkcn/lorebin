const fs = require('node:fs')
const settings = require('./settings.json')
const [action, value] = process.argv.slice(2)
const jobs = [
  {name: 'pear', done: false},
  {name: 'plum', done: true},
  {name: 'apple', done: false},
  {name: 'lime', done: false}
]

switch (action) {
  case 'export':
    fs.writeFileSync(1, jobs.map(job => job.name + '\n').join(''))
    break
  case 'open': {
    const open_tasks = jobs.filter(job => !job.done)
    for (const job of open_tasks) console.log(job.name)
    break
  }
  case 'bucket':
    console.log(Math.floor(Number(value) / 60))
    break
  case 'retry':
    console.log(settings.attempts - 1)
    break
  case 'retention':
    console.log(settings.days)
    break
  default:
    console.error('Unknown command')
    process.exitCode = 2
}
