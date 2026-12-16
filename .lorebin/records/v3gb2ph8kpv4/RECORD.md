# Dropped proposal for comparing runs in Lorebin

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:22.207Z
- UPDATED: 2026-12-16T02:09:40.604Z
- SLUG: experiment-compare
- FILES: src/main.zig, src/help.zig, tests/cli.sh
- DEPENDS-ON: 7dgs7ag37gn4
- SOURCE: xq3ywxafmprm, 8z90c28yemj8
- SOURCE: 21sxdh72g88y
- TAGS: dropped

## Objective

Let a reader compare an experiment with a baseline and see which differences in workload or environment affect the interpretation. Start with `lorebin experiment compare`.

## Acceptance criteria

- Show the original measurements, units, sample counts when known, absolute differences and meaningful relative differences. Cite the source run for each value in text and JSON.
- Flag differing workloads, platforms or revisions. Suppress misleading percentages for a zero baseline, missing data, incompatible units or a failed run.
- Test a known improvement, a regression and a failed run. Check the arithmetic against hand-calculated results and keep the original measurements unchanged.

## Resolution

Dropped from scope. Compare runs in the benchmark tool and save the conclusion in `Findings`.
