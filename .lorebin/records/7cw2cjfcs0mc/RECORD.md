# The revised Lorebin skill completed 44 of 54 paired workflows with three blocked writes

- TYPE: note
- CREATED: 2026-12-24T08:52:07.307Z
- UPDATED: 2026-12-24T08:52:07.307Z
- FILES: skills/lorebin/SKILL.md, benchmark/workflows/fixture.cjs, benchmark/workflows/run.cjs, tests/skill.sh
- SOURCE: n4hqcqgj381x
- DATA: {"original_sha256":"75790981971c3faa360fb9e228bdab7147393512d6dbe3b72554114b3c497ece","pairs":54,"prior":32,"revised":44,"reworded_sha256":"176cd27012b90830b92c0e0ed6e90d2e43fa42f820c05ecdcff28a9f1b7d2ac8"}
- COMMAND: node benchmark/runs/skill-gaps-2026-12-24/report.cjs
- ACTION: {"id":"7cw2cjfcs0mc","action":"create","statement":"df5936856942c9c45476397801541422c907eeaf39c77c6d1f3dec7cda8406a6","created":{"at":"2026-12-24T08:52:07.307Z","actor":"akc"},"data":{"command":"node benchmark/runs/skill-gaps-2026-12-24/report.cjs"}}

The revised guide passed 31 of 36 trials with the original wording and 13 of 18 with reworded requests. The prior guide passed 22 and 10 respectively in this run. It scored 26 of 36 on the original wording in the earlier run. The two guides triggered three blocked write attempts each. Keep the runner restrictions. On reworded requests both revised-guide fixes failed, despite passing all four original fix trials. In three reviews the agent inferred the regression from related memories without opening the actual diff.

## Evidence

The comparison used gpt-5.4-mini-2026-03-17 and gpt-5.4-nano-2026-03-17 on the same nine synthetic workflows with unchanged scoring. There were 13 paired wins, one loss on a lost claim response and 40 ties. The revised guide cost 53 extra initial tokens per trial and used 306729 input tokens overall versus 344444 previously. Rewording checks phrasing on familiar fixtures. The report and both sets of traces are in benchmark/runs/skill-gaps-2026-12-24/. The later review headings and UnknownAttempt guidance were tested offline only.
