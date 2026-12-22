# Lorebin gives no spelling suggestions until the project has a search index

- TYPE: note
- CREATED: 2026-12-22T03:29:21.716Z
- UPDATED: 2026-12-22T03:29:21.716Z
- FILES: src/spelling.zig, src/index.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"noIndexTotal":11,"noIndexWarned":0,"withIndexTotal":48,"withIndexWarned":47}
- COMMAND: node benchmark/offline/run.cjs --only check
- ACTION: {"id":"create","action":"create","revision":"27cf2e57712b2f44ccd55905999c6856c276841f3015e4b89fb5a31c54f54a32","created":{"at":"2026-12-22T03:29:21.716Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only check"}}

Saving a misspelled subject or context key prints a suggestion only if the index file exists. checkNames opens the index read-only and returns silently when that fails. A fresh clone or a new project has no index until the first lookup or sync, so its first saves get no suggestions.
