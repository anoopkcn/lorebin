# Dropped proposal for an experiment walkthrough

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:22.236Z
- UPDATED: 2026-12-16T02:09:40.661Z
- SLUG: experiment-example
- FILES: website/docs/index.html, skills/lorebin/references/records.md, tests/cli.sh
- DEPENDS-ON: v3gb2ph8kpv4
- SOURCE: c8jpvx35wx5f, xq3ywxafmprm
- SOURCE: 21sxdh72g88y
- TAGS: dropped

## Objective

Give developers and agents a worked example they can follow offline. Show how a performance regression becomes useful evidence during a later review.

## Acceptance criteria

- Use a small local example with recorded measurements and explain which results are historical. Reproduce the workflow without access to a cluster or a benchmark service.
- Show how to save two runs, compare them, find the failed approach from a source change and identify a changed verification input. Link each conclusion to its run.
- Run the documented commands in a clean fixture and check the returned record IDs, evidence and warnings. Include an example of a conclusion the measurements do not support.

## Resolution

Dropped from scope. The existing note `c8jpvx35wx5f` already shows how to report a failed optimization.
