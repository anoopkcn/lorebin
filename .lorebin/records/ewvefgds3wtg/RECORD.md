# Serve search and context from structured SQLite records

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:52:08.076Z
- FILES: src/index.zig, src/metadata.zig, src/sqlite.zig, src/retrieval.zig, src/Catalog.zig, src/ContextQuery.zig
- VERIFIED: 2026-12-12
- SOURCE: cv3fnmcnt1g0, xaxm33vpq51m
- ACTION: {"id":"ewvefgds3wtg","action":"create","statement":"04e99b6ca23c302bf81e8f645da1f6e1bc29f5f319423d0f9742d4eb7056a67c","created":{"at":"2026-12-12T18:52:08.076Z"},"data":{}}
- ACTION: {"id":"import-ewvefgds3wtg","action":"close","statement":"04e99b6ca23c302bf81e8f645da1f6e1bc29f5f319423d0f9742d4eb7056a67c","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Index record summaries, sections, file paths, tags and links alongside SQLite FTS5. Make both retrieval commands query these fields without parsing unchanged records. Preserve freshness checks, rankings, link traversal and the existing JSON format.

## Resolution

Schema version 5 stores summaries in `records` and ordered rows in `sections`, `files`, `tags` and `links`. Section offsets refer to the Markdown in `docs`. Updates replace the affected rows in the same transaction as the full-text entries. A version 4 cache rebuilds from the project records.

Both retrieval commands check file metadata and compare content revisions when a file's stamp is missing or stale. Only new or changed records need parsing. SQLite selects direct matches, linked evidence and replacement chains. Zig scores the selected records and applies the passage budget. A file-only query can still read the catalog directly when the index is unavailable.

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all nine unit tests and both shell suites on macOS. The tests cover migration, invalid section offsets, field ordering, CRLF records, incoming links, edits and deletion. On 90 generated records with cycles, overlapping file paths and mixed line endings, 144 queries returned identical JSON before and after the context change. Another 144 comparisons without links matched the phase 1 build.

In an instrumented build, upgrading a 1,000-record index called `Record.parse` 1,000 times. Warm text and file queries and a touch without a content change each made zero calls. A single edited record required one call. Deleting it required none. SQLite's integrity check passed, and the metadata tables had no orphaned rows.

Both commands detected same-size edits with the modification time restored and served unchanged results from a read-only cache. Linux, Windows and network filesystems were not tested.
