# Delete a record's attachments when it is removed

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T01:10:54.362Z
- UPDATED: 2026-12-27T01:15:53.017Z
- SLUG: remove-attachments
- SOURCE: 7ebbt8vpttpj
- ACTION: {"id":"bsj511ejvs6h","action":"create","statement":"a6e80f7a75efe6b26939a7f147dff259639dc8a1e635e89e2fe2957d1e3b1467","created":{"at":"2026-12-27T01:10:54.362Z","actor":"akc"},"data":{}}
- ACTION: {"id":"3ryzkv4ax406","action":"edit","statement":"60fedc3b7f2e57c4cff6ed9db4d06f6df985c42eca0681deb4e69c600d3dd510","created":{"at":"2026-12-27T01:15:53.017Z","actor":"akc"},"data":{}}
- ACTION: {"id":"pa67efa7qfrw","action":"close","statement":"60fedc3b7f2e57c4cff6ed9db4d06f6df985c42eca0681deb4e69c600d3dd510","created":{"at":"2026-12-27T01:15:53.017Z","actor":"akc"},"data":{"claim":"c-nk02p90g3qx9","result":"completed"}}

The remove command refuses a record whose directory holds anything besides RECORD.md. The user asked for remove to delete the attachments too when nothing else depends on the record. Mentions in other records and source files, and replaced records, still block it.

