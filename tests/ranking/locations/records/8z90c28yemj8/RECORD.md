# Speed up linked searches, record lookups and terminal lists in large projects

- TYPE: work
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

Keep search ranking, record resolution and terminal output stable while reducing repeated work. Measure the combined changes against 895c03f and check memory use during indexing and catalog scans.

## Resolution

Reuse full-text matches when a file or link query needs them twice. For at least 128 hits, score up to eight simple terms from token positions and load full text when the estimate cannot be used. For text-only searches without links, check the tag index first when at most 2,048 tag rows qualify.

Use indexes for slugs, ID prefixes, tag and file lists, and overview counts. Check short ID conflicts for up to 64 visible results against all records and suggestions. Keep the full scan for longer lists and older caches. A writable sync or save adds missing indexes without changing the cache version.

Build new indexes in batches of 1,024 records inside one transaction. Create secondary indexes after inserting the records. Reuse the same batch reader for reference scans and diagnostics, retaining only matches or the fields needed to check the graph. Allocate parsed records only when a record needs parsing.

## Verification

Debug and ReleaseSafe passed 33 unit tests and both shell suites on arm64 macOS with Zig 0.17.1. The smoke test passed. The fixed ranking report matched 895c03f. All 656 additional search comparisons matched byte for byte, as did nine terminal views and eight lookups. Eight concurrent writers made 120 edits. Search found each change once, and sync and doctor reported no issues.

In alternating ReleaseSafe runs against 895c03f, a two-word search on 10,000 generated tasks with one link fell from 674 to 37 ms. Across ten connected projects with 1,000 tasks each, brief search fell from 165 to 39 ms. At 100,000 tasks, showing a slug fell from 71 to 2.3 ms, editing by slug from 142 to 3.4 ms, and listing ten tasks in a terminal from 87 to 6.6 ms. An unfiltered two-word search fell from 580 to 221 ms. Single-word search times were almost unchanged.

At 100,000 tasks the median fresh build fell from 3.22 to 2.95 seconds. Peak memory fell from 355 to 22 MiB for a fresh build, 48 to 25 MiB for an unchanged sync, 393 to 38 MiB for doctor and 393 to 18 MiB for ref. Creating secondary indexes during insertion slowed builds in an earlier trial. Creating them after insertion reduced build time and left the final database about 1.1% larger than the original.

These measurements include process startup with a warm filesystem cache. They do not cover Linux, Windows, network storage or a cold filesystem cache.
