# The coverage cutoff silenced 13 of 66 real questions in three other projects

- TYPE: note
- CREATED: 2026-12-22T05:31:56.417Z
- UPDATED: 2026-12-22T05:31:56.437Z
- FILES: src/recall_query.zig, src/index.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"realQuestions":66,"silencedWithCutoff":13,"silencedWithout":0,"unrelatedQuestions":24,"unrelatedQuietWithCutoff":17,"unrelatedQuietWithout":6}
- COMMAND: node benchmark/offline/run.cjs --only typed,find
- ACTION: {"id":"create","action":"create","revision":"96a60a32436b565cc42b5a424a1552e7c1e40567539ec3baf0f75b8fee3cfbe3","created":{"at":"2026-12-22T05:31:56.417Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only typed,find"}}
- REVISITS: f5h1pxfa406x
- ACTION: {"id":"jxr5mdnk2mpp","action":"edit","revision":"c64648eebf914c24ec7dd781304bf9664ad0c8c393172fb4885b748f89c16e8e","created":{"at":"2026-12-22T05:31:56.437Z","actor":"akc"},"data":{}}

The cutoff was tuned on 12 unrelated questions and the Lorebin records only. In projects with everyday questions it returned nothing for real ones. Looser values traded one error for the other, and a value of 0.10 silenced no real question but no longer helped with unrelated ones. We removed it, because an empty answer to a real question costs more than weak results for an unrelated one.
