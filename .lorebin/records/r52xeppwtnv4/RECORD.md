# 0.10 - Show which findings need another check and why

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:02.125Z
- UPDATED: 2026-12-16T01:49:21.394Z
- SLUG: evidence-report
- TAGS: roadmap, v0.10
- FILES: src/main.zig, src/help.zig, src/verification.zig, tests/cli.sh, website/docs/index.html
- REQUIRES: 8p3yvv7ee5nm, mbr15fxfm40f
- SOURCE: s9mgd93vz9et, w0tp5m2hnc4a
- SOURCE: 21sxdh72g88y
- FILES: src/evidence.zig
- FILES: src/why.zig
- FILES: README.md
- FILES: skills/lorebin/references/handoff.md
- VERIFIED: 2026-12-16
- SOURCE: k6xk2cqqz6bz
- ACTION: {"id":"r52xeppwtnv4","action":"create","statement":"0289740b308a4e9a720f617651abb1b9310d76fead1746b10178e2e7aa4e80b1","created":{"at":"2026-12-15T22:04:02.125Z"},"data":{}}
- ACTION: {"id":"import-r52xeppwtnv4","action":"close","statement":"0289740b308a4e9a720f617651abb1b9310d76fead1746b10178e2e7aa4e80b1","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Help maintainers decide what to retest after a change. Keep verification under `show` for individual records and the project. Include relevant warnings in diff reviews.

## Acceptance criteria

- Show the last check, changed inputs, unknown conditions and a link to the original evidence. A changed input is a reason to investigate and does not disprove a finding.
- Support narrowing the report to changes since a local revision. Document how this filter differs from each record's verification baseline. Cover a missing revision and an empty report.
- Test text and JSON reports on a dependency upgrade that affects only some records. Measure Git calls on a project with many records. Verify that a diff review shows only warnings tied to its evidence. Keep each warning to the record ID and the reason to recheck it. Let readers open the record for details.

## Resolution

Keep the task summary short and use `lorebin show ID --evidence` to see changed, unchanged and unknown conditions with the original record path. Use `lorebin show --stale` to list affected records and `--limit` to shorten the list. Supply current versions with `--dependency NAME=VERSION` or `--tool NAME=VERSION`. Unknown conditions alone produce no warning.

The `--since REV` filter selects records with a changed input that also differs from that local revision. The comparison still uses each record's own check. Diff reviews warn only about records in the results. Staged reviews exclude later working tree edits.

## Verification

On arm64 macOS, Debug and ReleaseSafe passed 42 unit tests and five shell suites. The CLI tests cover two different dependencies, an empty report, missing revisions, text and JSON, superseded notes and the scope of staged and unstaged warnings. The tests also check that the standalone commands and incompatible views are rejected. The smoke test and Windows x64 cross-build passed. Windows and Linux execution remain untested.

With Git 2.56.0 and 1,000 records sharing a commit and input, Git Trace2 counted three calls for a dependency upgrade in a clean checkout, four for an unstaged edit and zero for brief search. Both `show --stale` reports matched the prototype JSON byte for byte for all 1,000 records. Each additional distinct clean baseline needs its own index comparison.

## Verification conditions (2026-12-16T01:43:18.715Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied input: src/evidence.zig
- Supplied input: src/why.zig
- Supplied input: src/main.zig
- Supplied input: src/verification.zig
- Supplied input: tests/cli.sh

## Verification conditions (2026-12-16T01:49:21.394Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied input: src/evidence.zig
- Supplied input: src/why.zig
- Supplied input: src/main.zig
- Supplied input: src/help.zig
- Supplied input: src/verification.zig
- Supplied input: tests/cli.sh
