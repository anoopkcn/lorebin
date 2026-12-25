# Phase 1 - Optimize catalog loading for unchanged projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.393Z
- SOURCE: xaxm33vpq51m
- FILES: src/Catalog.zig, src/index.zig, src/main.zig, src/retrieval.zig, tests/cli.sh
- VERIFIED: 2026-12-12
- ACTION: {"id":"cv3fnmcnt1g0","action":"create","statement":"7cb4c0c625451797c1ecda9e7f7aeaa3fea1ff02f230be2a92c4380326160854","created":{"at":"2026-12-12T18:17:55.393Z"},"data":{}}
- ACTION: {"id":"import-cv3fnmcnt1g0","action":"close","statement":"7cb4c0c625451797c1ecda9e7f7aeaa3fea1ff02f230be2a92c4380326160854","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Reduce the cost of searching unchanged projects while preserving detection of edits made outside Lorebin.

## Acceptance criteria

- Local search and context still find new records and same-size edits immediately and exclude deleted records.
- Repeating a query against unchanged records returns the same IDs, excerpts and ordering as before.

## Resolution

Literal search compares file metadata with SQLite stamps before loading Markdown. It reads new files and files whose stamps cannot be trusted, checks their revisions and refreshes the affected rows. It parses matches from the same SQLite transaction and sorts by rank and full ID in Zig. Sorting in SQLite caused broad queries to carry full Markdown through the sort.

`context` still parses the full catalog for links, files and tags. It can reuse cached text below the previous 256-record threshold. Both commands still check each file's metadata.

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all eight unit tests and both shell suites. The CLI tests cover new records, same-size edits, and deletions for both commands. Separate checks confirmed that both commands detected a same-size edit with the original modification time restored and served unchanged records from a read-only index with missing stamps.
