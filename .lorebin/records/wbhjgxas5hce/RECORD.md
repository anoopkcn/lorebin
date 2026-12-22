# Spelling suggestions now work before a project has a search index

- TYPE: note
- CREATED: 2026-12-22T03:45:19.670Z
- UPDATED: 2026-12-22T03:45:19.685Z
- FILES: src/spelling.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"exceptionsBlockedAfter":8,"exceptionsBlockedBefore":6,"exceptionsTotal":9,"noIndexTotal":11,"noIndexWarnedAfter":11,"noIndexWarnedBefore":0}
- COMMAND: node benchmark/offline/run.cjs --only check
- ACTION: {"id":"create","action":"create","revision":"6078723ee4be3b78a0b054666ecf85da4ddd7f1bf10dd6c544a1ee6bea01b02c","created":{"at":"2026-12-22T03:45:19.670Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only check"}}
- REVISITS: 866ta346hya1
- ACTION: {"id":"g5xy1v74c1t9","action":"edit","revision":"ed9668ac6db9d57c0baf09ca6f413f2d43740e05ed10dc444560b7241c64e0a4","created":{"at":"2026-12-22T03:45:19.685Z","actor":"akc"},"data":{}}

Saving a memory with a subject or context key now builds the index when it is missing. The same run checked exception types inside nested objects and lists. Both cases are now blocked, and only a value set to null is accepted, which is intended.
