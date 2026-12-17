# Rank broad searches before loading passages

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T21:47:51.742Z
- FILES: src/index.zig, src/preview.zig, src/retrieval.zig, src/ContextQuery.zig, src/Record.zig, src/metadata.zig, src/main.zig, tests/cli.sh
- SOURCE: wd7009ta144k
- VERIFIED: 2026-12-12

## Objective

Reduce the cost of broad queries while preserving ranking, match explanations, linked evidence and the exact passage budget.

## Findings

In a profile of `search cache` on 10,000 generated records, the previous build loaded 9,666 records and returned eight. Loading and scoring took about 39 ms of the 59 ms total. Passage assembly took about 3 ms.

FTS5 positions alone lost exact-match priority in 15 of 32 comparisons on mixed word forms. With a 19-byte budget, a title containing `Caches` displaced the body passage `Cold cache.` for the query `cache`. Verifying spelling after selecting the records was too late. In a separate prototype, storing a spelling ID for every token increased index size by 20% and rebuild time by 26%.

## Resolution

For a single stemmable term with at least 128 text hits, search uses an FTS5 auxiliary function to verify spelling in the original Markdown. Schema 7 stores byte and token boundaries, field weights and passage sizes for eligible ASCII records. The first stage visits matching fields to rank candidates and counts eligible passages. It tracks the smallest eligible passage separately for text matches and for matches that can include all sections.

The second stage loads complete records when at least one passage can fit. Skipped records still contribute to the omitted count. Both stages use the same SQLite transaction. Search reads complete records for file-only and linked-only matches, smaller queries and multi-term queries. It also uses the full scorer for non-ASCII text, split identifiers and headings with leading HTML comments. A comment before a heading can contain query terms that the Markdown parser excludes from the heading. The first search rebuilds a schema 6 cache from the Markdown files.

## Benchmark

The [project benchmark](../cv3fnmcnt1g0/bench_projects.py) compared `880282b` with the two-stage implementation. Both builds used Zig 0.17.1 in ReleaseSafe mode on an arm64 Mac running macOS 27.2.1. Each time is the median total in milliseconds over nine alternating runs. Each run invoked the CLI once per project.

| Projects x records | Five hits (ms) | Broad query (ms) | File only (ms) | Rebuild and query (ms) | Same-size edit (ms) |
|---|---|---|---|---|---|
| 20 x 200 | 49.38 -> 49.41 | 69.46 -> 55.84 | 48.21 -> 48.59 | 140.15 -> 142.99 | 58.71 -> 59.3 |
| 4 x 1,000 | 13.41 -> 13.2 | 31.27 -> 19.17 | 13.45 -> 13.45 | 99.4 -> 102.91 | 15.9 -> 16.06 |
| 1 x 10,000 | 13.72 -> 14.01 | 59.92 -> 26.47 | 13.64 -> 13.87 | 236.57 -> 246.86 | 15.49 -> 15.58 |

The SQLite file sizes were unchanged on these fixtures. The 10,000-record database used 28,450,816 bytes in both builds. Its new layout data occupied 1,920,000 bytes within those pages. Other record sizes may require additional pages.

## Verification

Debug and ReleaseSafe tests, the smoke test, a real schema 6 migration, a same-size edit with the modification time restored, repeated edits, SQLite integrity and FTS5 integrity all passed. The [concurrency test](../xq3ywxafmprm/stress.sh) retained all 120 appended lines. Linux and Windows were not tested.

All 15 benchmark cases and 714 comparisons on generated records with and without links returned identical JSON. These included mixed spelling, file filters, identifiers, Unicode, fenced code and seven budgets. A separate 131-record test confirmed that a match inside a comment before a heading no longer displaces a title that fits a 10-byte budget. The [relevance benchmark](../tn8s7yza9avh/bench.py) kept the same top-three scores of 14/16 on the original fixture and 16/16 on the enriched fixture.

In a temporary 10,000-record database, I invalidated the cached section offsets on every record except the eight returned by `search cache`. The output remained byte-for-byte identical and the damaged rows stayed untouched. In a separate test, requesting a record with invalid offsets triggered a successful rebuild.
