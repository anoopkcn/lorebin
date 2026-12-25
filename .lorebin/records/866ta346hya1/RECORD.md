# Lorebin gives no spelling suggestions until the project has a search index

- TYPE: note
- CREATED: 2026-12-22T03:29:21.716Z
- UPDATED: 2026-12-22T03:29:21.716Z
- FILES: src/spelling.zig, src/index.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"noIndexTotal":11,"noIndexWarned":0,"withIndexTotal":48,"withIndexWarned":47}
- COMMAND: node benchmark/offline/run.cjs --only check
- ACTION: {"id":"866ta346hya1","action":"create","statement":"2b0724139222cd6d9b4f1730f83b3cc6ef99fdc47e0f8ed40a2f9a398284534d","created":{"at":"2026-12-22T03:29:21.716Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only check"}}

Saving a misspelled subject or context key prints a suggestion only if the index file exists. checkNames opens the index read-only and returns silently when that fails. A fresh clone or a new project has no index until the first lookup or sync, so its first saves get no suggestions.
