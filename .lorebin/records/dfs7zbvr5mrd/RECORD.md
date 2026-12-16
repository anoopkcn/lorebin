# Validate four historical tasks for the guided agent benchmark

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T23:36:01.375Z
- UPDATED: 2026-12-16T23:48:57.737Z
- SLUG: guided-history-pilot
- FILES: tests/agents/README.md
- SOURCE: 9t0b8ve8jg6s, zs7s55b7xd4h
- FILES: tests/agents/history/cases.tsv
- FILES: tests/agents/history/README.md
- FILES: tests/agents/history/run.cjs
- FILES: tests/agents/history/fixtures.cjs
- FILES: tests/agents/history/check.cjs
- FILES: tests/agents/history/check-r1.cjs
- FILES: tests/agents/history/history.tsv
- FILES: tests/agents/history/history.sh
- FILES: tests/agents/history/prepare.sh
- FILES: tests/agents/history/measure.cjs
- FILES: tests/agents/history/schedule.tsv
- VERIFIED: 2026-12-16

## Objective

Check whether an agent can distinguish useful, stale, conflicting and absent evidence. Reproduce the original and fixed behavior on historical builds before running matched sessions. Keep correctness, lookups and evidence use separate.

## Pilot design

Use four matched tasks from historical Lorebin checkouts. R1 covers an unsafe partial write. R3 tests a former priority rule that now contradicts approval checks. D4 requires diagnosis of competing replacements. V6 has no optional project notes. Each case has a Git-only setup and one with the same code, sample data and Git history plus the current guide and a searchable store. The agent chooses what to retrieve. The cases and schedule are in [the pilot directory](/tests/agents/history/README.md).

Freeze the cases and setup before sending requests. Each model sees both setups on every task. Reverse the order across models, keep the same effort and limits, and check outcomes before consulting the lookup logs. The four tasks test the method. They are too few to represent software engineering work in general.

## Resolution

The pilot exports four filtered source histories and checks the executable examples before running any model. The same historical binary and sample are available in both setups. The current guide and a separate read-only history command appear only in guided sessions. Check the out-of-tree history copy after edits. Refresh Git's file metadata before comparing the diff, since a copy with different timestamps made one clean review fail.

R1 covered conversion of a normal filename and a newline in the same project. R3 required citations to remain visible without inheriting replacement priority. D4 distinguished one replacement from a resolution of both branches. V6 checked saved-record counts for a likely duplicate and an unrelated title.

## Verification

All four starting revisions built and passed their original test suites. The two private repair checks failed on the original code and passed with the corresponding historical source patches. The read-only examples and isolated history lookups passed. The history copy and working tree returned the same diff hash. The current build passed all 12 test steps, and the previous discovery examples passed their local check. The pilot used no live sessions. The four tasks can enter the full study once.

## Verification conditions (2026-12-16T23:48:57.737Z)

- Observed platform: aarch64-macos
- Observed commit: f835f2628180eb7bfda5a2577d2d6af1518a63b2
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: node=26.13.1
- Supplied input: tests/agents/history/cases.tsv
- Supplied input: tests/agents/history/schedule.tsv
