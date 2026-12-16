# 0.13 - Keep unrelated records out of diff reviews

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T21:47:21.613Z
- UPDATED: 2026-12-16T21:55:40.654Z
- SLUG: diff-precision
- TAGS: roadmap, v0.13
- FILES: src/identifiers.zig, src/diff.zig, tests/changes.sh, tests/ranking.sh
- DEPENDS-ON: chkhzgchasp9
- SOURCE: 07q2aea6359z, jv2prczep673
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-16

## Objective

Prevent common words in a changed identifier from pulling unrelated records into a review. Keep the matches that explain a change, including records that describe a name in ordinary prose.

## Acceptance criteria

- Use the baseline from `chkhzgchasp9` to identify why the unrelated records qualify. Apply a general matching rule that also works for identifiers outside the sample.
- Add regression tests for `why --diff` and `why --staged`. The isolated `open_tasks` change and the other negative cases must return no records. A mixed change must still return its supporting evidence.
- Check that `writerStreaming`, valid word pairs and the existing line cases still lead to the expected passages. Compare the same cases and limits before and after the change. Require higher precision with no loss of recall on the fixed cases.
- Run `zig build test` and `zig build ranking`. Record the scores, any change in ordering and remaining false matches.

## Resolution

The old matcher combined words from anywhere in a paragraph, even across table rows and alternatives such as `OPEN/CLOSED`. A prose match now needs two distinct whole words from the same name within three intervening words. Punctuation such as a slash, period or comma breaks the match. Three intervening words keep "The cache holds too many rows" while excluding the long gap between "open work" and "task list". This is a heuristic. It can miss relevant longer explanations. Exact identifiers and spelling variants still match directly.

In each mode on the [fixed cases](/tests/ranking/reviews/cases.tsv), unrelated records fell from 10 to 0 and precision rose from 37.5% to 100%. All four negative cases were empty. The cache explanation moved from third to first. The relative order of useful results stayed the same. Recall remained 6 of 8. The two indirect measurements behind `max_tasks` still need a history link or a separate search.

## Verification

The new regression test failed on the previous binary for `open_tasks`. The updated binary passed `zig build test --summary all`, `zig fmt --check src/identifiers.zig` and `zig build ranking` on macOS. The original search and line reports were unchanged. In the 11-record historical checkout the one-line diff returned nothing. Adding `writerStreaming` returned only `006jy5vvmyyf`.

## Verification conditions (2026-12-16T21:55:40.654Z)

- Observed platform: aarch64-macos
- Observed commit: f687c6a67556fb954533b484c401eddc6a80e4b6
- Observed local edits: yes
- Supplied input: src/identifiers.zig
