# Reduce the cost of broad context queries

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T20:52:00.001Z
- FILES: src/ContextQuery.zig, src/index.zig, tests/cli.sh
- VERIFIED: 2026-12-12
- SOURCE: ewvefgds3wtg

## Objective

Reduce the cost of scoring thousands of text matches without changing ranking, linked evidence, passage order or the omitted count.

## Attempts

[SQLite's account of Fossil](https://www.sqlite.org/np1queryprob.html) explains why small per-record lookups can work well in an embedded database. I tested joining the summary and Markdown into the candidate query on 10,000 records. I kept the simpler separate lookups.

[Elasticsearch fetches documents after ranking](https://artifacts.elastic.co/javadoc/org/elasticsearch/elasticsearch/9.0.8/org.elasticsearch.server/org/elasticsearch/search/fetch/FetchPhase.html). Lorebin needs the text to score each match and must count omitted passages. Skipping temporary storage for oversized passages left the median almost unchanged at 108.23 ms compared with 108.24 ms. I dropped this experiment.

[Git's filesystem monitor](https://github.blog/engineering/infrastructure/improve-git-monorepo-performance-with-a-file-system-monitor/) tracks changes between commands. This could reduce file checks, but it requires a persistent process and a full scan when the event history is incomplete. Lorebin still checks file metadata on every query.

## Resolution

SQLite selects records on the calling thread. Up to four workers score separate ranges of text matches, each with its own Porter tokenizer and scratch space. They write to fixed positions so that completion order cannot affect ranking or the passage budget. Queries with fewer than 128 text matches use the calling thread alone.

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed nine unit tests and both shell suites on macOS. Linux, Windows and single-core machines were not tested.
