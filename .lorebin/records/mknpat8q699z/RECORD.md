# 0.12 - Measure whether automatic retrieval prevents repeated mistakes

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-15T22:04:53.548Z
- UPDATED: 2026-12-16T01:28:20.971Z
- SLUG: agent-results
- TAGS: roadmap
- FILES: tests/skill.sh, tests/ranking.sh, skills/lorebin/SKILL.md
- DEPENDS-ON: nwz193t4g55g
- SOURCE: gz3crnw7vg0y, k35zp617errb
- SOURCE: 21sxdh72g88y
- TAGS: v0.12

## Objective

Run the same problems in fresh sessions under all three conditions. Determine where supplying evidence from source locations and diffs improves the work, and where it adds noise.

## Acceptance criteria

- Use a reproducible agent workflow to provide relevant evidence at the start of editing and before review. Verify which records reached each session. Keep the source-only group isolated from Lorebin.
- Repeat each condition and vary run order. Report correctness, repeated mistakes, time and token use per case with the versions, number of trials and missing measurements.
- Count the context Lorebin adds across each session, including instructions, search results, misses and follow-up reads. Distinguish token estimates from measured counts.
- Inspect regressions and false positives, including the case without evidence. Save the findings in a task or note and state what the sample supports. Record concrete follow-ups for failures.

## Next step

Replay the pilot case under all three conditions and verify that the evidence available to each session matches the plan before running the rest.
