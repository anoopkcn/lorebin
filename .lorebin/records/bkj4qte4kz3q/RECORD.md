# Detect conflicting current decisions by key and scope

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T23:23:41.679Z
- UPDATED: 2026-12-15T23:57:18.433Z
- FILES: src/Catalog.zig, src/Record.zig, src/main.zig
- SOURCE: 8cmhyh4gzs2d
- FILES: src/Project.zig
- FILES: src/Replacements.zig
- FILES: src/List.zig
- FILES: src/metadata.zig
- FILES: src/index.zig
- FILES: src/remove.zig
- FILES: src/retrieval.zig
- FILES: src/why.zig
- FILES: src/help.zig
- FILES: tests/decisions.sh
- FILES: tests/cli.sh
- FILES: tests/smoke.sh
- FILES: build.zig
- FILES: README.md
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- FILES: skills/lorebin/references/records.md
- VERIFIED: 2026-12-15
- ACTION: {"id":"bkj4qte4kz3q","action":"create","statement":"9b872418a9a28dea22ce4351194bddc85ec1c94923559409840b0529f6b0b380","created":{"at":"2026-12-15T23:23:41.679Z"},"data":{}}
- ACTION: {"id":"import-bkj4qte4kz3q","action":"close","statement":"9b872418a9a28dea22ce4351194bddc85ec1c94923559409840b0529f6b0b380","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Give decisions a stable key and scope. Detect multiple current choices for the same key and scope in a checkout, including changes introduced by a merge. Let an explicit replacement resolve the conflict without losing history.

## Acceptance criteria

- Support assigning the fields to new and existing decisions and keep older records readable.
- Check normal writes and report conflicts in Markdown through `lorebin doctor`.
- Test distinct scopes, unapproved proposals, replacement chains and competing replacements.

## Resolution

Task `zy3zm116ezvp` removed this experiment before release. Use `--type decision` and link approved replacements with `--supersedes ID`. Lorebin checks for competing replacements. Reviewers compare the text of decisions that have no common predecessor.

The experiment required a stable key and optional scope. It checked the Markdown under a write lock, rejected competing writes and removals, and stored both fields in version 13 of the index. It could only compare decisions that used matching labels. Maintaining those labels added work for people writing decisions and still left contradictions across different keys undetected.

The experiment assigned keys to `8134qvebzdgr`, `w0tp5m2hnc4a`, `0fht20a6nxm8` and `e2z4c29cg2bb`. All four records have been restored, and the index uses version 12 again.

## Verification

The experimental tests rejected competing writes, allowed different scopes, simulated merged records, checked both conflicting summaries and resolved conflicts with an explicit replacement. They also covered invalid names, old records without keys, drafts, a stale index, removal and concurrent writers. Five repeated runs passed before the experiment was removed.

Debug and ReleaseSafe each passed 40 unit tests and four shell suites on arm64 macOS with Zig 0.17.1. The smoke test, formatting checks and project diagnostics passed. Windows x64 compiled. Linux and Windows execution were not tested.
