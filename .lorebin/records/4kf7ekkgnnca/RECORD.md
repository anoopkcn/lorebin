# Compare handoff evidence in Markdown and Lorebin with fresh agents

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T01:10:02.061Z
- UPDATED: 2026-12-17T01:25:08.866Z
- SLUG: handoff-transfer
- FILES: tests/agents/handoff/README.md
- SOURCE: 5xpmwj1cvntr
- FILES: tests/agents/handoff/RESULTS.md
- FILES: tests/agents/handoff/readers.csv
- FILES: tests/agents/handoff/producer.csv
- FILES: tests/agents/handoff/results.cjs
- VERIFIED: 2026-12-17

## Objective

Measure the cost of recording one investigation and compare how fresh sessions use the same findings with Git alone, Markdown, manual Lorebin lookup and automatic retrieval. Separate recovery of otherwise unavailable evidence from savings on work that agents can repeat.

## Progress

An investigator measured a synthetic upload incident. A timed writing step produced four handoff notes. The source and independently computed measurements agreed. Each of the 32 reader setups passed the offline checks. The notes are identical across Markdown and Lorebin. Each question runs with both models in groups of four, with the original logs available in half of the groups.

## Findings

All 24 sessions with notes recovered the measurements. Git alone recovered them in the four sessions with logs. All four Git readers without logs acknowledged the missing evidence. Automatic Lorebin retrieval was faster than Markdown in seven of eight matched comparisons. One pair accounted for 92% of the reported token difference. Writing the four notes took 27.2 seconds and 13,761 tokens. The [report](/tests/agents/handoff/RESULTS.md) separates capture cost and reuse from the cost of the original investigation.

## Verification conditions (2026-12-17T01:25:08.865Z)

- Observed platform: aarch64-macos
- Observed commit: 8edeb0873cdcd742ad0bf72c86ae30da8427878f
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied input: tests/agents/handoff/readers.csv
- Supplied input: tests/agents/handoff/producer.csv
- Supplied input: tests/agents/handoff/results.cjs
