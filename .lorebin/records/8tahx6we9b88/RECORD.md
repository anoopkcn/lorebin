# 0.13 - Keep unrelated records out of diff reviews

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T21:47:21.613Z
- UPDATED: 2026-12-16T21:55:40.654Z
- SLUG: diff-precision
- TAGS: roadmap, v0.13
- FILES: src/identifiers.zig, src/diff.zig, tests/changes.sh
- SOURCE: 07q2aea6359z
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-16
- ACTION: {"id":"8tahx6we9b88","action":"create","statement":"d41647547bf526965b89e2610e08423098c66f70c6bffedcb23c5c820518e3b7","created":{"at":"2026-12-16T21:47:21.613Z"},"data":{}}
- ACTION: {"id":"import-8tahx6we9b88","action":"close","statement":"d41647547bf526965b89e2610e08423098c66f70c6bffedcb23c5c820518e3b7","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Prevent common words in a changed identifier from pulling unrelated records into a review. Keep the matches that explain a change, including records that describe a name in ordinary prose.

## Acceptance criteria

- Add regression tests for `why --diff` and `why --staged`. The isolated `open_tasks` change and the other negative cases must return no records. A mixed change must still return its supporting evidence.
- Check that `writerStreaming`, valid word pairs and the existing line cases still lead to the expected passages. Compare the same cases and limits before and after the change. Require higher precision with no loss of recall on the fixed cases.

## Resolution

The old matcher combined words from anywhere in a paragraph, even across table rows and alternatives such as `OPEN/CLOSED`. A prose match now needs two distinct whole words from the same name within three intervening words. Punctuation such as a slash, period or comma breaks the match. Three intervening words keep "The cache holds too many rows" while excluding the long gap between "open work" and "task list". This is a heuristic. It can miss relevant longer explanations. Exact identifiers and spelling variants still match directly.

## Verification

The new regression test failed on the previous binary for `open_tasks`. The updated binary passed `zig build test --summary all` and `zig fmt --check src/identifiers.zig` on macOS.

## Verification conditions (2026-12-16T21:55:40.654Z)

- Observed platform: aarch64-macos
- Observed commit: f687c6a67556fb954533b484c401eddc6a80e4b6
- Observed local edits: yes
- Supplied input: src/identifiers.zig
