# Phase 3 - Search independent indices with a shared context budget

- TYPE: task
- STATUS: CLOSED
- DEPENDS-ON: 20261212-rcqveb4420, 20261212-rcqvbc1rya
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam, 20261212-xxxptmgmjz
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

The [broad query optimization](../20261212-x214d6qgad/RECORD.md) can still skip records before loading their Markdown. If at most `B` bytes remain and the shortest eligible passage needs `m` bytes, skip the record when `m > B`. Otherwise the record either consumes at least `m` bytes or has fewer than `m` bytes available. The next record has at most `max(B - m, m - 1)` bytes. This bound can load extra records but keeps every passage that could fit after merging.

## Benchmark

The [benchmark](bench_global.py) compares separate local searches at `dcbaaff` with one `search --global` at `c766fe1`. I built both with Zig 0.17.1 in ReleaseSafe mode on arm64 macOS 27.2.1. Each row reports medians over nine alternating runs using the [Phase 1 fixtures](../20261212-rcqveb4420/RECORD.md). The separate columns sum all invocations per run. Times include process startup and output capture. The JSON byte counts include metadata, checkout paths and formatting outside the passage budget.

| Projects x records | Query | Separate (ms) | Global (ms) | Separate JSON (bytes) | Global JSON (bytes) |
|---|---|---|---|---|---|
| 20 x 200 | Five hits per project | 53.38 | 10.35 | 164980 | 11580 |
| 20 x 200 | Broad | 59.43 | 19.20 | 218820 | 11881 |
| 20 x 200 | File only | 52.83 | 9.94 | 144360 | 11218 |
| 20 x 200 | Rebuild and search | 145.55 | 98.02 | 164980 | 11580 |
| 20 x 200 | Same-size edit | 62.74 | 19.99 | 32040 | 17841 |
| 4 x 1000 | Five hits per project | 14.25 | 7.28 | 32756 | 11566 |
| 4 x 1000 | Broad | 20.08 | 13.72 | 42720 | 11485 |
| 4 x 1000 | File only | 14.06 | 7.06 | 41024 | 11061 |
| 4 x 1000 | Rebuild and search | 103.80 | 96.59 | 32756 | 11566 |
| 4 x 1000 | Same-size edit | 16.76 | 9.88 | 6628 | 7020 |
| 1 x 10000 | Five hits | 12.70 | 12.74 | 8231 | 8901 |
| 1 x 10000 | Broad | 26.20 | 26.68 | 11645 | 12717 |
| 1 x 10000 | File only | 13.45 | 13.78 | 10248 | 11052 |
| 1 x 10000 | Rebuild and search | 242.68 | 243.29 | 8231 | 8901 |
| 1 x 10000 | Same-size edit | 15.85 | 15.70 | 1647 | 1781 |

The largest savings came from searching many small projects. A single large project had similar timings and larger JSON because scoped results include the project ID and root. The separate searches each had an 8000-byte budget. Global search shared 8000 bytes across the run, so output size and formatting costs differed.

```sh
zenv run claude-tools python -B .lorebin/records/20261212-rcqvjgppke/bench_global.py /path/to/baseline /path/to/candidate
```

## Verification

Debug, ReleaseSafe and smoke tests passed on macOS. The CLI fixture covers three projects with overlapping paths and IDs, a preferred clone, an 18-byte limit, a same-size external edit and an unavailable project. All 15 single-project benchmark cases matched the previous JSON byte for byte across three runs. I also compared 132 broad searches against a separate greedy selection from the full ranking. The fixture used three projects with 160 records each and paragraphs of varying lengths that all matched the query. Every comparison matched, including omitted counts. Linux and Windows x86_64 builds cross-compiled but did not run here.
