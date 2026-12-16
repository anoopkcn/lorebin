# 0.12 - Build a fair test of how Lorebin affects engineering work

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-15T22:04:53.512Z
- UPDATED: 2026-12-16T02:09:40.718Z
- SLUG: agent-baseline
- TAGS: roadmap
- FILES: tests/ranking.sh, tests/ranking/queries.tsv, tests/skill.sh
- SOURCE: gz3crnw7vg0y, s48vf2rq9zk0, w73r9vy801x4
- TAGS: v0.12
- DEPENDS-ON: qrb0hy9qacp7

## Objective

Freeze the tasks, scoring rules and `v0.7.5` baseline before changing retrieval. Measure whether fresh agents solve real problems correctly and avoid repeating failed approaches.

## Acceptance criteria

- Select historical problems covering debugging, performance and a handoff, plus a case with no useful evidence. Prepare isolated starting states with only the information available at that point. Keep future commits and solutions out of reach.
- Define three comparable conditions. Give one group source and Git history alone, another the same project with `v0.7.5` search, and the third the same evidence with automatic retrieval. Hold the model, task, tools and budget constant where possible.
- Specify correctness checks, repeated mistakes, elapsed time and token use. Record missing measurements and expected variation. Separate setup costs from solving time.
- Run a pilot of the first two conditions with fresh sessions. Save reproducible inputs, version information and outcomes without retaining private transcripts.

## Next step

Choose a historical change whose earlier investigation was already available before the fix. Prepare a clean checkout and confirm that the solution cannot be read from later history or records.
