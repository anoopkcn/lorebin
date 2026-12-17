# Compare guided history with Git on 24 historical tasks

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-16T23:49:26.477Z
- UPDATED: 2026-12-17T00:01:40.565Z
- SLUG: guided-history-study
- FILES: tests/agents/history/README.md
- SOURCE: dfs7zbvr5mrd

## Objective

Validate each historical problem before running the full 96-session comparison. Keep the prior four offline examples in the study, use the fixed order and prevent the optional history from exposing future solutions. Report correctness and use of evidence separately.

## Progress

All 24 starting revisions passed their original suites. The 12 patch checks rejected each starting program and accepted the corresponding historical change. I also substituted incomplete behaviors, such as dropping the second worktree revision or handling only one search scope. Each check rejected its incomplete implementation. The read-only exercises reproduce the observations used for review.
