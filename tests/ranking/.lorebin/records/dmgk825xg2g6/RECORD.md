# Skip redundant hashing on cache hits and sync from a compact metadata table

- TYPE: task
- CREATED: 2026-12-12T02:46:21.086Z
- STATUS: CLOSED
- TAGS: performance
- FILES: src/Catalog.zig, src/Record.zig, src/index.zig

## Findings

- On a warm cache hit in `Catalog.load`, `loadRecord` formatted each file's stamp into the arena with `arena.print` only to discard it if it matched the cached stamp, and `Record.parse` still ran Blake3 over all 15 MB of cached record text even though `index.Cached.revision` already holds the exact hash stored with that text. `Record.parse` also used two-pass `arena.print` to build `.lorebin/records/<id>/RECORD.md`.
- `index.sync` scanned `docs LEFT JOIN stamps`, which forced SQLite FTS5 to read all 15 MB of `docs_content` (because `markdown` lives in the same B-tree row as `id` and `revision`) plus 10,000 B-tree lookups into `stamps` on every `search` and every `ls` after an edit.
- Both `index.readCache` and `index.sync` ran binary searches or hash-map lookups for every row even when rows arrive in sorted ID order.

## Resolution (2026-12-12)

- Formatted file stamps into a stack buffer in `index.stamp` and reused the cached stamp and cached Blake3 `revision` on cache hits in `Catalog.loadRecord`, skipping redundant Blake3 hashing and arena allocations. Replaced `arena.print` with `mem.concat` in `Record.parse`.
- Bumped the index schema to version 3: moved `id` and `revision` into `stamps(doc INTEGER PRIMARY KEY, id TEXT, revision TEXT, stamp TEXT)` and dropped `revision UNINDEXED` from `docs USING fts5(id, markdown)`. `index.sync` now reads only the compact `stamps` table without touching `docs_content` or joining tables, updates stamps with `UPDATE stamps SET stamp = ? WHERE doc = ?` only when needed, and uses `sqlite3_last_insert_rowid` instead of tracking `last_doc`. Existing version 2 indexes rebuild automatically on first use.
- Added a sequential cursor fast-path before falling back to binary search (`readCache`) or hash lookup (`sync`).

## Verification (2026-12-12)

- `zig build && zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` pass all 7/7 steps and 7/7 unit tests, including an updated `Catalog.zig` unit test checking cached revision reuse.
- Ran `.lorebin/records/xq3ywxafmprm/stress.sh` (8 concurrent `append`, `ls`, `search` loops of 15 rounds on 1000 records): all 120 lines persisted and matched search, leaving 1000 docs, 1000 stamps, and 0 orphans.
- Verified seamless v2-to-v3 cache upgrade on this repository with `zig-out/bin/lorebin search performance` (empty stderr) and `zig-out/bin/lorebin doctor`.
- Interleaved ReleaseSafe benchmark (`.lorebin/records/xq3ywxafmprm/hpc_bench.py`) comparing baseline `87ec64d` vs this change (medians in ms, identical `ls --json` and `search --json`):

| Records | `ls` | `search` | `ls` after one edit | `ls` without index | `search` without index |
|---|---|---|---|---|---|
| 100 | 2.8 -> 2.9 | 3.9 -> 3.6 | 2.7 -> 2.7 | 2.9 -> 2.9 | 4.8 -> 4.8 |
| 1000 | 5.1 -> 4.9 | 5.4 -> 4.8 | 6.1 -> 5.2 | 18.6 -> 18.2 | 19.2 -> 19.0 |
| 10000 | 23.8 -> 19.5 | 28.4 -> 20.5 | 29.7 -> 21.5 | 163.8 -> 163.4 | 169.2 -> 165.1 |
