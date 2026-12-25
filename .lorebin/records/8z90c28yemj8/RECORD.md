# Speed up linked searches, record lookups and terminal lists in large projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T21:16:24.834Z
- UPDATED: 2026-12-15T21:33:37.530Z
- TAGS: performance
- FILES: src/index.zig, src/ShortIds.zig, src/preview.zig
- FILES: src/Catalog.zig
- FILES: src/sync.zig
- FILES: src/source.zig
- FILES: src/Changes.zig
- FILES: src/sqlite.zig
- FILES: src/List.zig
- FILES: src/main.zig
- FILES: src/Registry.zig
- FILES: src/Replacements.zig
- FILES: src/remove.zig
- FILES: tests/cli.sh
- VERIFIED: 2026-12-15
- ACTION: {"id":"8z90c28yemj8","action":"create","statement":"3fae8def2ad5093949a29718ab863e5d135e478b5e6188ea26c704216452eb17","created":{"at":"2026-12-15T21:16:24.834Z"},"data":{}}
- ACTION: {"id":"import-8z90c28yemj8","action":"close","statement":"3fae8def2ad5093949a29718ab863e5d135e478b5e6188ea26c704216452eb17","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

Keep search ranking, record resolution and terminal output stable while reducing repeated work. Measure the combined changes against 895c03f and check memory use during indexing and catalog scans.

## Resolution

Reuse full-text matches when a file or link query needs them twice. For at least 128 hits, score up to eight simple terms from token positions and load full text when the estimate cannot be used. For text-only searches without links, check the tag index first when at most 2,048 tag rows qualify.

Use indexes for slugs, ID prefixes, tag and file lists, and overview counts. Check short ID conflicts for up to 64 visible results against all records and suggestions. Keep the full scan for longer lists and older caches. A writable sync or save adds missing indexes without changing the cache version.

Build new indexes in batches of 1,024 records inside one transaction. Create secondary indexes after inserting the records. Reuse the same batch reader for reference scans and diagnostics, retaining only matches or the fields needed to check the graph. Allocate parsed records only when a record needs parsing.

## Verification

Debug and ReleaseSafe passed 33 unit tests and both shell suites on arm64 macOS with Zig 0.17.1. The smoke test passed. All 656 search comparisons matched byte for byte, as did nine terminal views and eight lookups. Eight concurrent writers made 120 edits. Search found each change once, and sync and doctor reported no issues.
