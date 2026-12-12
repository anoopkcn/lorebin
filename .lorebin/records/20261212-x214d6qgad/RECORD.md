# Rank broad searches before loading passages

- TYPE: task
- STATUS: OPEN
- FILES: src/index.zig, src/preview.zig, src/retrieval.zig, src/ContextQuery.zig, src/Record.zig, src/metadata.zig, src/main.zig, tests/cli.sh
- SOURCE: 20261212-w78zj7y8hy

## Objective

Reduce the cost of broad queries while preserving ranking, match explanations, linked evidence and the exact passage budget.

## Findings

In a profile of `search cache` on 10,000 generated records, the previous build loaded 9,666 records and returned eight. Loading and scoring took about 39 ms of the 59 ms total. Passage assembly took about 3 ms.

FTS5 positions alone lost exact-match priority in 15 of 32 comparisons on mixed word forms. With a 19-byte budget, a title containing `Caches` displaced the body passage `Cold cache.` for the query `cache`. Verifying spelling after selecting the records was too late. In a separate prototype, storing a spelling ID for every token increased index size by 20% and rebuild time by 26%.
