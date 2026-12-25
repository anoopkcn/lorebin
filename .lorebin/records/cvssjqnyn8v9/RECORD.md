# Synchronize the search index with Markdown records

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-13T03:04:29.899Z
- TAGS: performance
- FILES: src/index.zig, src/main.zig, tests/cli.sh
- IMPLEMENTS: w0tp5m2hnc4a
- UPDATED: 2026-12-22T00:46:02.469Z
- ACTION: {"id":"cvssjqnyn8v9","action":"create","statement":"7d14d54ccf2e5507b645f67557d0f0204a66583131a3e69dfadbce42f5ab9485","created":{"at":"2026-12-13T03:04:29.899Z"},"data":{}}
- ACTION: {"id":"f52y4y35yb5c","action":"edit","statement":"2d0304ebec244ab6e37dc6c1adc8831d50517176c832be7873d1753699be4663","created":{"at":"2026-12-22T00:46:02.469Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-cvssjqnyn8v9","action":"close","statement":"2d0304ebec244ab6e37dc6c1adc8831d50517176c832be7873d1753699be4663","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Ordinary searches use SQLite without enumerating records. Run `lorebin sync` after editing Markdown directly or switching Git branches. Use `lorebin search --refresh QUERY` to refresh every checkout in that search. The first search or sync builds the index from all records. The sync counts describe records added to, changed in or removed from the index.

Lorebin serializes record saves and index refreshes within a checkout. It removes `.lorebin/cache/index.ready` before publishing a record and restores it after SQLite commits the update for that record. If the process stops between those steps, the next search checks the Markdown files before serving results. A failed sync rolls back changes to an existing valid index. Commands such as `ls` and `doctor` still read current records without publishing a new search index.

## Verification

`zig build test` and the macOS smoke test passed. The CLI tests cover direct edits, concurrent updates, failed refreshes, deleted records, cross-project refreshes, a missing index, an interrupted save and a failed SQLite write. In a separate test, 20 concurrent create, append and close sequences with five syncs produced 20 searchable closed tasks. The next sync reported no outstanding changes. The Windows x64 build compiled. I did not run it on Windows.
