# The coverage cutoff silenced 13 of 66 real questions in three other projects

- TYPE: note
- CREATED: 2026-12-22T05:31:56.417Z
- UPDATED: 2026-12-22T05:31:56.437Z
- FILES: src/recall_query.zig, src/index.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"realQuestions":66,"silencedWithCutoff":13,"silencedWithout":0,"unrelatedQuestions":24,"unrelatedQuietWithCutoff":17,"unrelatedQuietWithout":6}
- COMMAND: node benchmark/offline/run.cjs --only typed,find
- ACTION: {"id":"1g7yyg9brr7p","action":"create","statement":"e43ace2033a5c59ef636be3766634356ae0aefb900a972df73507fc6b8e539c1","created":{"at":"2026-12-22T05:31:56.417Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only typed,find"}}
- REVISITS: f5h1pxfa406x
- ACTION: {"id":"jxr5mdnk2mpp","action":"edit","statement":"498506ea9f54e8f8fffa4115765eefd01a18b27c533814c12451eccaeef06e40","created":{"at":"2026-12-22T05:31:56.437Z","actor":"akc"},"data":{}}

The cutoff was tuned on 12 unrelated questions and the Lorebin records only. In projects with everyday questions it returned nothing for real ones. Looser values traded one error for the other, and a value of 0.10 silenced no real question but no longer helped with unrelated ones. We removed it, because an empty answer to a real question costs more than weak results for an unrelated one.
