# 0.9 - Give reviewers a read-only summary of relevant project history

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:36.796Z
- UPDATED: 2026-12-16T00:22:41.717Z
- SLUG: diff-command
- TAGS: roadmap, v0.9
- FILES: src/main.zig, src/help.zig, tests/cli.sh, skills/lorebin/references/records.md, website/docs/index.html
- REQUIRES: 07q2aea6359z
- SOURCE: gjw8p9vkbqhm, vc2qh3gtfpzg, k35zp617errb
- FILES: src/diff.zig
- FILES: src/why.zig
- FILES: tests/changes.sh
- FILES: README.md
- VERIFIED: 2026-12-16
- ACTION: {"id":"mbr15fxfm40f","action":"create","statement":"bb0ea4c8a63c6aa10460f9cffadcbf7171b2a8f16404d7654b8608eaff99ef6f","created":{"at":"2026-12-15T22:03:36.796Z"},"data":{}}
- ACTION: {"id":"import-mbr15fxfm40f","action":"close","statement":"bb0ea4c8a63c6aa10460f9cffadcbf7171b2a8f16404d7654b8608eaff99ef6f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Expose diff review to developers and agents before a commit. Keep `lorebin review ID` dedicated to suggestion replies. Try `lorebin why --diff` and `lorebin why --staged` as the first interface.

## Acceptance criteria

- Make the selected Git snapshot clear. For each finding, show the changed location, cited record, passage and reason to inspect it. Expose the same evidence in JSON.
- Distinguish a clean tree, a review with no matches, skipped files and an unsuccessful Git lookup. The command must leave records, suggestions and Git state untouched.
- Document a pre-commit example for people and agents. Exercise both diff modes and the existing suggestion review flow in `zig build test`.

## Resolution

Use `lorebin why --staged` to review the next commit and `lorebin why --diff` to review tracked changes since staging. Text and JSON distinguish a clean comparison, a review without matches, skipped input and a failed Git lookup. The JSON includes paths and line ranges on both sides, identifiers, citations and omissions. The existing suggestion review command is unchanged.

## Verification

The Debug and ReleaseSafe suites passed all 39 unit tests and five shell suites, including the suggestion flow. The tests compared repeated JSON output, the Git index and working files. The smoke test and Windows x64 cross-build passed. Linux and Windows execution were not tested.
