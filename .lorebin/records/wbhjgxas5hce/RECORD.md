# Spelling suggestions now work before a project has a search index

- TYPE: note
- CREATED: 2026-12-22T03:45:19.670Z
- UPDATED: 2026-12-22T03:45:19.685Z
- FILES: src/spelling.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"exceptionsBlockedAfter":8,"exceptionsBlockedBefore":6,"exceptionsTotal":9,"noIndexTotal":11,"noIndexWarnedAfter":11,"noIndexWarnedBefore":0}
- COMMAND: node benchmark/offline/run.cjs --only check
- ACTION: {"id":"wbhjgxas5hce","action":"create","statement":"82b5d694af015e3e2245ea697dcd54447d9e1e6cb65627cb607dc6ed828d4ac6","created":{"at":"2026-12-22T03:45:19.670Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only check"}}
- REVISITS: 866ta346hya1
- ACTION: {"id":"g5xy1v74c1t9","action":"edit","statement":"76108d23cdbd1c87cab1f855313d2de3d003dd716c40e2ee7b23297978ec93f5","created":{"at":"2026-12-22T03:45:19.685Z","actor":"akc"},"data":{}}

Saving a memory with a subject or context key now builds the index when it is missing. The same run checked exception types inside nested objects and lists. Both cases are now blocked, and only a value set to null is accepted, which is intended.
