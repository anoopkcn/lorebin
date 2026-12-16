# 0.8 - Test whether a line of code leads to the right investigation

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:11.648Z
- UPDATED: 2026-12-15T22:29:51.829Z
- SLUG: why-cases
- TAGS: roadmap, v0.8
- FILES: tests/ranking.sh, tests/ranking/queries.tsv
- SOURCE: gz3crnw7vg0y, c8jpvx35wx5f, xq3ywxafmprm, bw66ay91j7ez
- FILES: tests/ranking/locations.sh
- FILES: tests/ranking/locations/cases.tsv
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-15

## Objective

Measure how well Lorebin can explain an unfamiliar line when the reader only knows its location. Freeze the examples so later edits to this project cannot change the answers.

## Acceptance criteria

- Include the tag filter cutoff in `src/index.zig` and the worker limit in `src/Catalog.zig` from `v0.7.5`. Identify the expected record and the passage that explains each trade-off.
- Include a file with many unrelated records, a line with no evidence and an identifier that shares only a common word with a finding.
- Report the rank of the expected record, whether the supporting passage was returned and any unsupported matches. Record the baseline for file search and for queries built from identifiers.
- Run the cases against an isolated copy twice and verify that the results agree. Keep the existing `zig build ranking` results comparable.

## Resolution

Run `zig build ranking` or run just the location cases with `sh tests/ranking/locations.sh zig-out/bin/lorebin` after `zig build`. The [cases](../../../tests/ranking/locations/cases.tsv) use the 32 fixed ranking records plus the two target records and their five sources. Each search runs against two independently indexed copies. The script compares the full JSON responses before scoring the target rank, the exact passage and any records returned without a listed supporting passage.

The excerpts preserve lines 27-29 of `src/index.zig` and 114-120 of `src/Catalog.zig` from `v0.7.5`. The report uses line numbers within the excerpts. Line 10 of `c8jpvx35wx5f` explains how enumerating a common tag slowed a selective search. It does not establish an optimal cutoff. Line 24 of `xq3ywxafmprm` explains why the loader caps concurrency at four tasks.

## Baseline

With local search and an 8,000-byte passage budget, file search alone missed both targets. The table gives the rank of the target record and the number of returned records without a supporting passage. Every ranked target included the expected passage.

| Identifier | File alone | File and identifier | File and separate words |
|---|---|---|---|
| `max_tag_rows` | Miss, 3 unsupported | Miss, 3 unsupported | Rank 1, 4 unsupported |
| `max_tasks` | Miss, 3 unsupported | Rank 1, 0 unsupported | Rank 2, 0 unsupported |
| `solar_azimuth` | 0 matches | 0 matches | 0 matches |
| `invoice_rows` | 0 matches | 0 matches | 4 unsupported |

Splitting the tag identifier recovered the note. Splitting the worker identifier moved the earlier cache investigation ahead of the task that set the limit. The unrelated `invoice rows` query matched on `rows` alone. These cases measure the fixed examples only.

## Verification

With Zig 0.17.1, `zig build test --summary all` passed all eight steps. Two runs of `zig build ranking` produced identical reports. All 12 location searches agreed across copies. The original report matched the output before the change byte for byte, including 18 of 20 targets in the first three results and a mean reciprocal rank of 0.9250. The seven added records and two excerpts matched `v0.7.5` byte for byte.

In a temporary copy with a 200-byte budget, `max_tasks` ranked first without the expected passage. The report marked the passage as missing. Separate checks confirmed that a mismatched identifier and a difference between the two JSON responses both failed the benchmark.
