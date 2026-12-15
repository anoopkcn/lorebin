# Phase 1 - Optimize catalog loading and benchmark search scalability

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.393Z
- SOURCE: xaxm33vpq51m, wyggq9cprb27
- FILES: src/Catalog.zig, src/index.zig, src/main.zig, src/retrieval.zig, tests/cli.sh
- VERIFIED: 2026-12-12

## Objective

Reduce the cost of searching unchanged projects while preserving detection of edits made outside Lorebin. Establish a baseline for many small projects before combining their results.

## Acceptance criteria

- The benchmark separates file checks, parsing and query time and reports the effect of the optimization across project sizes.
- Local search and context still find new records and same-size edits immediately and exclude deleted records.
- Repeating a query against unchanged records returns the same IDs, excerpts and ordering as before.

## Resolution

Literal search compares file metadata with SQLite stamps before loading Markdown. It reads new files and files whose stamps cannot be trusted, checks their revisions and refreshes the affected rows. It parses matches from the same SQLite transaction and sorts by rank and full ID in Zig. Sorting in SQLite caused broad queries to carry full Markdown through the sort.

`context` still parses the full catalog for links, files and tags. It can reuse cached text below the previous 256-record threshold. Both commands still check each file's metadata.

## Benchmark

The [benchmark](bench_projects.py) compares ReleaseSafe binaries built with Zig 0.17.1 on an arm64 Mac running macOS 27.2.1. The baseline was `8c22668`. Each cell gives the median total time in milliseconds across nine runs before and after the change. Each run invoked the CLI once per project in sequence, alternating which build ran first. All paired JSON outputs matched byte for byte.

| Projects x records | Warm search (ms) | Warm context (ms) | Search without index (ms) | Search after one edit per project (ms) |
|---|---|---|---|---|
| 20 x 200 | 71.82 -> 49.97 | 73.11 -> 55.31 | 150.52 -> 150.46 | 82.66 -> 60.56 |
| 4 x 1,000 | 16.23 -> 14.56 | 16.53 -> 16.75 | 112.09 -> 111.12 | 19.30 -> 17.10 |
| 1 x 10,000 | 20.56 -> 14.83 | 22.21 -> 21.94 | 275.57 -> 272.83 | 23.06 -> 17.61 |

Use the [existing generator](../sy4zby8j0r9z/bench.py) through the benchmark script. Each project contains five matches for `zircon`. The edit case replaces a token in place with one of the same length and searches immediately for the new token.

```sh
zenv run claude-tools python -B .lorebin/records/cv3fnmcnt1g0/bench_projects.py /path/to/baseline /path/to/candidate
```

In separate temporary builds, timers around `Project.statListed`, `Record.parse` and `literalMatches` measured warm literal searches. These medians cover 11 runs per size. File checks and parsing sum elapsed time across workers, so they can exceed wall time. The query column excludes parsing inside `literalMatches`. Directory enumeration, index synchronization and process startup are outside these measurements.

| Records | File checks (ms) | Parsing (ms) | Query and match formatting (ms) | Records parsed |
|---|---|---|---|---|
| 200 | 0.548 -> 0.485 | 0.490 -> 0.004 | 0.113 -> 0.120 | 200 -> 5 |
| 1,000 | 2.299 -> 2.403 | 0.997 -> 0.004 | 0.106 -> 0.128 | 1,000 -> 5 |
| 10,000 | 28.651 -> 28.353 | 10.057 -> 0.004 | 0.124 -> 0.143 | 10,000 -> 5 |

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all eight unit tests and both shell suites. The CLI tests cover new records, same-size edits, and deletions for both commands. Separate checks confirmed that both commands detected a same-size edit with the original modification time restored and served unchanged records from a read-only index with missing stamps.

The [concurrency test](../xq3ywxafmprm/stress.sh) ran eight workers for 15 rounds on 1,000 records. All 120 appended lines appeared in search results. The index had 1,000 documents, 1,000 stamps and no orphaned stamps. Linux, Windows and network filesystems were not tested.
