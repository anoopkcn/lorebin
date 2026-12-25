# Rank broad searches before loading passages

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T21:47:51.742Z
- FILES: src/index.zig, src/preview.zig, src/retrieval.zig, src/ContextQuery.zig, src/Record.zig, src/metadata.zig, src/main.zig, tests/cli.sh
- SOURCE: wd7009ta144k
- VERIFIED: 2026-12-12
- ACTION: {"id":"97ea5jdpajgn","action":"create","statement":"e913b834b1498be7d32c297daa8fcf2215fbdd1a38a17a361a0f776c809a0b65","created":{"at":"2026-12-12T21:47:51.742Z"},"data":{}}
- ACTION: {"id":"import-97ea5jdpajgn","action":"close","statement":"e913b834b1498be7d32c297daa8fcf2215fbdd1a38a17a361a0f776c809a0b65","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Reduce the cost of broad queries while preserving ranking, match explanations, linked evidence and the exact passage budget.

## Findings

The old implementation loaded the full record before checking whether the result would fit the passage budget.

FTS5 positions alone lost exact-match priority in 15 of 32 comparisons on mixed word forms. With a 19-byte budget, a title containing `Caches` displaced the body passage `Cold cache.` for the query `cache`. Verifying spelling after selecting the records was too late. In a separate prototype, storing a spelling ID for every token increased index size by 20% and rebuild time by 26%.

## Resolution

For a single stemmable term with at least 128 text hits, search uses an FTS5 auxiliary function to verify spelling in the original Markdown. Schema 7 stores byte and token boundaries, field weights and passage sizes for eligible ASCII records. The first stage visits matching fields to rank candidates and counts eligible passages. It tracks the smallest eligible passage separately for text matches and for matches that can include all sections.

The second stage loads complete records when at least one passage can fit. Skipped records still contribute to the omitted count. Both stages use the same SQLite transaction. Search reads complete records for file-only and linked-only matches, smaller queries and multi-term queries. It also uses the full scorer for non-ASCII text, split identifiers and headings with leading HTML comments. A comment before a heading can contain query terms that the Markdown parser excludes from the heading. The first search rebuilds a schema 6 cache from the Markdown files.

## Verification

Debug and ReleaseSafe tests, the smoke test, a real schema 6 migration, a same-size edit with the modification time restored, repeated edits, SQLite integrity and FTS5 integrity all passed. Linux and Windows were not tested.

In a temporary 10,000-record database, I invalidated the cached section offsets on every record except the eight returned by `search cache`. The output remained byte-for-byte identical and the damaged rows stayed untouched. In a separate test, requesting a record with invalid offsets triggered a successful rebuild.
