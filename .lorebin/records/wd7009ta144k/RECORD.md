# Unify ranked search on one SQLite full-text index

- TYPE: task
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

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all nine unit tests and both shell suites. The smoke test, a real schema 5 upgrade, a same-size edit with the original modification time restored and the FTS5 integrity check passed. Linux and Windows were not tested.
