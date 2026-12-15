# Track Lorebin development in this repository

- TYPE: task
- CREATED: 2026-12-11T23:47:23.020Z
- STATUS: CLOSED
- TAGS: workflow
- FILES: AGENTS.md

## Objective

Use the repository's own build of Lorebin to track development. A contributor should be able to find open work and resume it from a fresh checkout without a separate task list.

## Findings

Running `todo --file tests/cli.sh` reports two comments from a shell heredoc. Both belong to the TODO conversion test. I left those examples intact and checked source scanning and context retrieval in a temporary project.

## Resolution

Initialized the project at the repository root. `AGENTS.md` describes how to find work, record progress and close a task. The two reproduced bugs have separate tasks linked to this record.

## Verification

`zig build test` passed on macOS with Zig 0.17.1. In a temporary copy containing only the tracked records and cache ignore rule, I ran the CLI from a subdirectory. `ready` listed three tasks, each with findings and a next step in `resume`. `doctor` returned no issues. File-based context found the retrieval bug, `ref` found both linked tasks and search found this closed task after rebuilding the cache.
