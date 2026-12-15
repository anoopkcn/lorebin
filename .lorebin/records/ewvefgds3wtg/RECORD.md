# Serve search and context from structured SQLite records

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:52:08.076Z
- FILES: src/index.zig, src/metadata.zig, src/sqlite.zig, src/retrieval.zig, src/Catalog.zig, src/ContextQuery.zig
- VERIFIED: 2026-12-12
- SOURCE: cv3fnmcnt1g0, xaxm33vpq51m

## Objective

Index record summaries, sections, file paths, tags and links alongside SQLite FTS5. Make both retrieval commands query these fields without parsing unchanged records. Preserve freshness checks, rankings, link traversal and the existing JSON format.

## Resolution

Schema version 5 stores summaries in `records` and ordered rows in `sections`, `files`, `tags` and `links`. Section offsets refer to the Markdown in `docs`. Updates replace the affected rows in the same transaction as the full-text entries. A version 4 cache rebuilds from the project records.

Both retrieval commands check file metadata and compare content revisions when a file's stamp is missing or stale. Only new or changed records need parsing. SQLite selects direct matches, linked evidence and replacement chains. Zig scores the selected records and applies the passage budget. A file-only query can still read the catalog directly when the index is unavailable.

## Benchmark

The [phase 1 benchmark](../cv3fnmcnt1g0/bench_projects.py) compared `4384646` with the version 5 index on an arm64 Mac running macOS 27.2.1. Both builds used Zig 0.17.1 in ReleaseSafe mode. Each cell gives the median total time in milliseconds across nine runs before and after the change. The benchmark alternated which build ran first and launched the CLI once per project. The paired JSON outputs matched byte for byte.

| Projects x records | Warm search (ms) | Warm context (ms) | Search without index (ms) | Search after one edit per project (ms) |
|---|---|---|---|---|
| 20 x 200 | 50.30 -> 51.36 | 56.70 -> 53.21 | 157.54 -> 170.66 | 61.78 -> 63.79 |
| 4 x 1,000 | 14.49 -> 14.40 | 17.11 -> 14.97 | 113.29 -> 125.60 | 17.47 -> 18.01 |
| 1 x 10,000 | 15.26 -> 15.10 | 22.68 -> 15.58 | 278.71 -> 310.87 | 17.64 -> 17.94 |

The warm query matched five records per project. In a separate five-run comparison on 10,000 records, the median time for `context cache`, which matched almost every record, rose from 100.44 ms to 112.74 ms. The index grew from 28,581,888 to 31,404,032 bytes.

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all nine unit tests and both shell suites on macOS. The tests cover migration, invalid section offsets, field ordering, CRLF records, incoming links, edits and deletion. On 90 generated records with cycles, overlapping file paths and mixed line endings, 144 queries returned identical JSON before and after the context change. Another 144 comparisons without links matched the phase 1 build.

In an instrumented build, upgrading a 1,000-record index called `Record.parse` 1,000 times. Warm text and file queries and a touch without a content change each made zero calls. A single edited record required one call. Deleting it required none. SQLite's integrity check passed, and the metadata tables had no orphaned rows.

Both commands detected same-size edits with the modification time restored and served unchanged results from a read-only cache. The [concurrency test](../xq3ywxafmprm/stress.sh) retained all 120 appended lines on 256 records. Linux, Windows and network filesystems were not tested.
