# Dropped proposal for comparing runs in Lorebin

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:22.207Z
- UPDATED: 2026-12-16T02:09:40.604Z
- SLUG: experiment-compare
- FILES: src/main.zig, src/help.zig, tests/cli.sh
- REQUIRES: 7dgs7ag37gn4
- SOURCE: 8z90c28yemj8
- SOURCE: 21sxdh72g88y
- TAGS: dropped
- ACTION: {"id":"v3gb2ph8kpv4","action":"create","statement":"5c1617b304764d4b1cb13ad6443a7654db965b7fd30249bf3d5151fd7b968183","created":{"at":"2026-12-15T22:04:22.207Z"},"data":{}}
- ACTION: {"id":"import-v3gb2ph8kpv4","action":"close","statement":"5c1617b304764d4b1cb13ad6443a7654db965b7fd30249bf3d5151fd7b968183","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let a reader compare an experiment with a baseline and see which differences in workload or environment affect the interpretation. Start with `lorebin experiment compare`.

## Acceptance criteria

- Show the original measurements, units, sample counts when known, absolute differences and meaningful relative differences. Cite the source run for each value in text and JSON.
- Flag differing workloads, platforms or revisions. Suppress misleading percentages for a zero baseline, missing data, incompatible units or a failed run.
- Test a known improvement, a regression and a failed run. Check the arithmetic against hand-calculated results and keep the original measurements unchanged.

## Resolution

Dropped from scope. Keep the conclusion in `Findings`.
