# Compare guided history with Git on 24 historical tasks

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-16T23:49:26.477Z
- UPDATED: 2026-12-17T00:45:59.899Z
- SLUG: guided-history-study
- FILES: tests/agents/history/README.md
- SOURCE: dfs7zbvr5mrd
- FILES: tests/agents/history/RESULTS.md
- FILES: tests/agents/history/results-2026-12-17.csv
- FILES: tests/agents/history/summarize.cjs
- FILES: tests/agents/history/measure.cjs
- VERIFIED: 2026-12-17

## Objective

Validate each historical problem before running the full 96-session comparison. Keep the prior four offline examples in the study, use the fixed order and prevent the optional history from exposing future solutions. Report correctness and use of evidence separately.

## Progress

All 24 starting revisions passed their original suites. The 12 patch checks rejected each starting program and accepted the corresponding historical change. I also substituted incomplete behaviors, such as dropping the second worktree revision or handling only one search scope. Each check rejected its incomplete implementation. The read-only exercises reproduce the observations used for review.

## Findings

Guided lookup passed 47 of 48 trials. Git alone passed 46. The single difference came from a regression test that assumed a fixed order for equally ranked titles. On pairs where both passed, guided lookup used about 7.5% more tokens for each model. The eight sessions with empty stores made 74 successful searches without finding any records. Test whether an explicit empty-store result reduces repeated searches. The [study report](/tests/agents/history/RESULTS.md) explains the grading, the replacement of one contaminated run and the limits of the comparison.

## Verification conditions (2026-12-17T00:45:59.898Z)

- Observed platform: aarch64-macos
- Observed commit: 8fa794f09475d253a5753db65591b9931783f055
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied input: tests/agents/history/results-2026-12-17.csv
- Supplied input: tests/agents/history/summarize.cjs
