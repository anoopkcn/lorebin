# Phase 3 - Search independent indices with a shared context budget

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.445Z
- DEPENDS-ON: cv3fnmcnt1g0, 5ywm12hwfgj2
- SOURCE: xaxm33vpq51m, e2z4c29cg2bb
- FILES: src/Registry.zig, src/index.zig, src/retrieval.zig, src/main.zig, tests/cli.sh
- VERIFIED: 2026-12-12

## Objective

Let developers find evidence across selected projects without running a separate process for each project or multiplying the context budget.

## Acceptance criteria

- One Lorebin process queries each selected project's SQLite FTS5 index independently. Results in the terminal and JSON identify the source project and its project-relative paths.
- A shared ranking gives local evidence a small preference while allowing a stronger external match to rank first. Apply `--max-bytes` once across the selected passages and their headings.
- Searches detect external edits. An unavailable project does not prevent results from available projects.

## Resolution

Use `search --global` for all registered projects or repeat `--project ID` to select projects. Local search remains the default. Each scoped match identifies its project and checkout. Lorebin resolves one checkout per project, ranks its links locally and closes the SQLite transaction before querying the next checkout. The final ranking favors local results on a score tie and shares one passage budget.

## Broad queries

Trimming each project's results to the full budget before merging can discard a passage that fits the final result. For example, with 18 bytes available, a 17-byte passage could displace a later 13-byte passage. If an external match takes 5 bytes first, the 17-byte passage no longer fits and the 13-byte passage does.

The [broad query optimization](../97ea5jdpajgn/RECORD.md) can still skip records before loading their Markdown. If at most `B` bytes remain and the shortest eligible passage needs `m` bytes, skip the record when `m > B`. Otherwise the record either consumes at least `m` bytes or has fewer than `m` bytes available. The next record has at most `max(B - m, m - 1)` bytes. This bound can load extra records but keeps every passage that could fit after merging.

## Verification

Debug, ReleaseSafe and smoke tests passed on macOS. The CLI fixture covers three projects with overlapping paths and IDs, a preferred clone, an 18-byte limit, a same-size external edit and an unavailable project.
