# Reduce the cost of broad context queries

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T20:52:00.001Z
- FILES: src/ContextQuery.zig, src/index.zig, tests/cli.sh, .lorebin/records/cv3fnmcnt1g0/bench_projects.py
- VERIFIED: 2026-12-12
- SOURCE: ewvefgds3wtg

## Objective

Reduce the cost of scoring thousands of text matches without changing ranking, linked evidence, passage order or the omitted count.

## Attempts

[SQLite's account of Fossil](https://www.sqlite.org/np1queryprob.html) explains why small per-record lookups can work well in an embedded database. I tested joining the summary and Markdown into the candidate query on 10,000 records. The median for `context cache` fell from 109.70 ms to 107.42 ms across nine runs. I kept the simpler separate lookups.

[Elasticsearch fetches documents after ranking](https://artifacts.elastic.co/javadoc/org/elasticsearch/elasticsearch/9.0.8/org.elasticsearch.server/org/elasticsearch/search/fetch/FetchPhase.html). Lorebin needs the text to score each match and must count omitted passages. Skipping temporary storage for oversized passages left the median almost unchanged at 108.23 ms compared with 108.24 ms. I dropped this experiment.

[Git's filesystem monitor](https://github.blog/engineering/infrastructure/improve-git-monorepo-performance-with-a-file-system-monitor/) tracks changes between commands. This could reduce file checks, but it requires a persistent process and a full scan when the event history is incomplete. Lorebin still checks file metadata on every query.

## Resolution

SQLite selects records on the calling thread. Up to four workers score separate ranges of text matches, each with its own Porter tokenizer and scratch space. They write to fixed positions so that completion order cannot affect ranking or the passage budget. Queries with fewer than 128 text matches use the calling thread alone.

## Benchmark

The [project benchmark](../cv3fnmcnt1g0/bench_projects.py) compared `4be6504` with parallel scoring on an arm64 Mac running macOS 27.2.1. Both builds used Zig 0.17.1 in ReleaseSafe mode. Each cell gives the median total CLI time in milliseconds across nine alternating runs before and after the change. The selective query matched five records per project. The broad query matched 9,666 of the 10,000 records in the largest project.

| Projects x records | Selective `context zircon` (ms) | Broad `context cache` (ms) |
|---|---|---|
| 20 x 200 | 53.56 -> 54.73 | 90.67 -> 74.66 |
| 4 x 1,000 | 15.09 -> 14.77 | 53.40 -> 34.99 |
| 1 x 10,000 | 15.53 -> 15.42 | 112.90 -> 66.11 |

## Verification

All paired benchmark outputs matched byte for byte. The same check passed for 144 queries on 1,050 linked records and 132 comparisons covering worker thresholds, file matches and byte budgets. A four-worker test exposed an integer overflow in the experimental worker count. The CLI suite now exercises all four workers on 300 matches and checks title order and stemming reasons.

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed nine unit tests and both shell suites on macOS. Linux, Windows and single-core machines were not tested.
