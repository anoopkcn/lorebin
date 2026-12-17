# Unify ranked search on one SQLite full-text index

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T21:10:14.287Z
- FILES: src/index.zig, src/metadata.zig, src/ContextQuery.zig, src/retrieval.zig, src/main.zig, src/help.zig, tests/cli.sh, tests/smoke.sh, README.md, skills/lorebin/SKILL.md
- VERIFIED: 2026-12-12
- SOURCE: skrdc3keq39d

## Objective

Replace the separate line-based and ranked commands with one ranked `search` command. Compare it with the previous `context` command before deciding whether to commit.

## Resolution

Schema 6 uses a single Porter FTS5 index over the original Markdown, record IDs and split identifier parts. The index stores positions so that IDs and version strings can match as phrases. The `records` table holds the Markdown used for scoring and excerpts. An index from schema 5 rebuilds automatically.

`search` accepts the former `context` options and returns the same ranked JSON structure. Exact word matches rank above matches based only on stemming. Scripts that relied on numbered lines need to switch to passages.

## Benchmark

The [project benchmark](../cv3fnmcnt1g0/bench_projects.py) compared `context` at `3641d67` with the unified `search` command. Both builds used Zig 0.17.1 in ReleaseSafe mode on an arm64 Mac running macOS 27.2.1. Each timing is the median total time in milliseconds over nine runs, alternating which build ran first. Each run invoked the CLI once per project. The size column sums the SQLite files across each group.

| Projects x records | Index (bytes) | Five hits (ms) | Broad query (ms) | File only (ms) | Missing index (ms) | Same-size edit (ms) |
|---|---|---|---|---|---|---|
| 20 x 200 | 14,417,920 -> 12,697,600 | 50.23 -> 49.58 | 72.42 -> 69.70 | 49.98 -> 49.32 | 167.06 -> 139.80 | 62.33 -> 58.98 |
| 4 x 1,000 | 12,795,904 -> 11,567,104 | 13.63 -> 13.26 | 33.30 -> 31.84 | 13.87 -> 13.43 | 124.83 -> 100.03 | 17.09 -> 16.22 |
| 1 x 10,000 | 31,404,032 -> 28,450,816 | 13.01 -> 13.00 | 63.94 -> 59.96 | 14.04 -> 13.97 | 308.53 -> 236.09 | 15.45 -> 15.43 |

The broad query matched 9,666 records in the largest project. All paired benchmark outputs matched byte for byte. The largest gain was in rebuild time. Small differences in warm selective queries may reflect run-to-run variation.

```sh
zenv run claude-tools python -B .lorebin/records/cv3fnmcnt1g0/bench_projects.py /path/to/old/lorebin /path/to/new/lorebin
```

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all nine unit tests and both shell suites. The smoke test, a real schema 5 upgrade, a same-size edit with the original modification time restored and the FTS5 integrity check passed. The [concurrency test](../xq3ywxafmprm/stress.sh) found all 120 appended lines. Linux and Windows were not tested.

The [relevance benchmark](../tn8s7yza9avh/bench.py) placed the expected record in the top three for 14 of 16 queries on the original fixture and 16 of 16 on the enriched fixture in both builds. A separate set of 144 queries on generated linked records returned identical JSON. A CLI regression test checks the intentional change to exact-match priority.
