const settings = require('./settings.json')

function ingest(upload, send, log) {
  let offset = 0
  for (let n = 0; n <= settings.gaps.length; n++) {
    const key = upload.id + '-' + (n + 1)
    const result = send(upload, key, settings.timeout)
    log({id: upload.id, lane: upload.lane, region: upload.region, attempt: n + 1,
      key, start: offset, duration: result.duration, status: result.status})
    if (result.status === 'ok' || result.status === 'invalid' || n === settings.gaps.length) break
    offset += result.duration + settings.gaps[n]
  }
}

module.exports = ingest
