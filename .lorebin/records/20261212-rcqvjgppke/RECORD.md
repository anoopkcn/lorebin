# Phase 3 - Search independent indices with a shared context budget

- TYPE: task
- STATUS: OPEN
- DEPENDS-ON: 20261212-rcqveb4420, 20261212-rcqvbc1rya
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Let developers find evidence across selected projects without running a separate process for each project or multiplying the context budget.

## Acceptance criteria

- One Lorebin process queries each selected project's SQLite FTS5 index independently. Results in the terminal and JSON identify the source project and its project-relative paths.
- A shared ranking gives local evidence a small preference while allowing a stronger external match to rank first. Apply `--max-bytes` once across the selected passages and their headings.
- Searches detect external edits. An unavailable project does not prevent results from available projects.

## Verification

Run `zig build test`. Compare single-project results with the existing CLI. Test three roots with overlapping paths and IDs, an external edit and a small shared budget. Repeat the phase 1 benchmarks in one process and report elapsed time and output size separately.

## Next step

Trace where `src/retrieval.zig` ranks candidates and selects passages. Separate those steps so the caller can merge candidates across projects before spending the byte budget.
