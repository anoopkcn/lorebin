# Implement a scoped graph of typed engineering memories

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T11:03:48.811Z
- UPDATED: 2026-12-17T11:32:13.160Z
- FILES: src/graph.zig
- SOURCE: k1jjcywjrhva
- FILES: src/model.zig
- FILES: src/Record.zig
- FILES: src/metadata.zig
- FILES: src/index.zig
- FILES: src/main.zig
- FILES: tests/graph.sh
- SUBJECT: lorebin.memory
- VERIFIED: 2026-12-17

Represent five native record kinds with a tagged union. Resolve scoped decisions through explicit overrides, traverse typed relationships, and remove redundant CLI entry points.

## Resolution

Lorebin stores observations, findings, decisions, constraints and work in a Zig tagged union. Markdown holds the record and SQLite indexes its subject, conditions, metrics and links. The migration changed 128 TYPE headers among the 134 records tracked at the starting commit. A byte comparison found no other changes to those records.

Resolve choices against exact conditions. An explicit override narrows a choice. Supersession retires it at the same scope. Explain follows the evidence or its consequences. Verification is separate from applicability. Numeric observations and the descriptive command come from the writer. Lorebin cannot catch a transcription error by comparing them with a live process.

## Verification

The build, all 44 Zig tests, eight shell suites, smoke test and offline discovery, handoff and lifecycle checks passed. The README example returned 4 for priority traffic, 16 for normal traffic and unknown without a lane. Indexed queries, the Markdown fallback and a rebuilt index agreed. A disposable version 7 registry retained both suggestion IDs, duplicate detection and its manual acceptance policy.

The ranking benchmark found 18 of 20 targets with recall. Line, staged and unstaged review each found 6 of 8 relevant records and no unrelated records. The lifecycle check used scripted answers. No fresh model trials were run.

## Verification conditions (2026-12-17T11:32:13.160Z)

- Observed platform: aarch64-macos
- Observed commit: 63e1489bc022c339a546b6c9fe6dfebaa6d421de
- Observed local edits: yes
- Supplied input: src/model.zig
- Supplied input: src/graph.zig
- Supplied input: src/Record.zig
- Supplied input: tests/graph.sh
