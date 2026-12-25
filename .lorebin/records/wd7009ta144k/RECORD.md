# Unify ranked search on one SQLite full-text index

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T21:10:14.287Z
- FILES: src/index.zig, src/metadata.zig, src/ContextQuery.zig, src/retrieval.zig, src/main.zig, src/help.zig, tests/cli.sh, tests/smoke.sh, README.md, skills/lorebin/SKILL.md
- VERIFIED: 2026-12-12
- SOURCE: skrdc3keq39d
- ACTION: {"id":"wd7009ta144k","action":"create","statement":"d6cecee02761abf4d0c96088188c54d10dd974015adf3363b622078986f9476e","created":{"at":"2026-12-12T21:10:14.287Z"},"data":{}}
- ACTION: {"id":"import-wd7009ta144k","action":"close","statement":"d6cecee02761abf4d0c96088188c54d10dd974015adf3363b622078986f9476e","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Replace the separate line-based and ranked commands with one ranked `search` command. Compare it with the previous `context` command before deciding whether to commit.

## Resolution

Schema 6 uses a single Porter FTS5 index over the original Markdown, record IDs and split identifier parts. The index stores positions so that IDs and version strings can match as phrases. The `records` table holds the Markdown used for scoring and excerpts. An index from schema 5 rebuilds automatically.

`search` accepts the former `context` options and returns the same ranked JSON structure. Exact word matches rank above matches based only on stemming. Scripts that relied on numbered lines need to switch to passages.

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all nine unit tests and both shell suites. The smoke test, a real schema 5 upgrade, a same-size edit with the original modification time restored and the FTS5 integrity check passed. Linux and Windows were not tested.
