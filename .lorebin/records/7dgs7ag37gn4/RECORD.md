# Dropped proposal for experiment commands

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:22.177Z
- UPDATED: 2026-12-16T02:09:40.546Z
- SLUG: experiment-save
- FILES: src/Record.zig, src/main.zig, src/index.zig, tests/cli.sh
- REQUIRES: 8twas93qbzs4
- SOURCE: w0tp5m2hnc4a
- SOURCE: 21sxdh72g88y
- TAGS: dropped
- ACTION: {"id":"7dgs7ag37gn4","action":"create","statement":"72da464cb014e89a285477586e57b9e3f2025d90044020126f7ddedfc43d16e1","created":{"at":"2026-12-15T22:04:22.177Z"},"data":{}}
- ACTION: {"id":"import-7dgs7ag37gn4","action":"close","statement":"72da464cb014e89a285477586e57b9e3f2025d90044020126f7ddedfc43d16e1","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let a developer start an experiment, add a run and find the result again by workload, symptom or file. Preserve failed attempts alongside successful ones.

## Acceptance criteria

- Implement creation, append and inspection through the CLI using the agreed format. Keep the existing record editing and synchronization behavior for non-experimental records.
- Validate run identifiers, units and attachment paths. Reject a duplicate run or an invalid input without losing earlier samples. Treat stored commands as text and keep attachment lookups inside the record directory.
- Test search and JSON inspection after a manual edit, a fresh index and a missing attachment. A failed run must remain searchable even when it has no metrics.

## Resolution

Dropped from scope. Keep supporting files with the task or note that explains the result.
