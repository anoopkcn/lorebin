# Compare automatic Lorebin and Markdown ranking with identical reader tools

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T02:00:31.738Z
- UPDATED: 2026-12-17T02:11:00.110Z
- SLUG: automatic-handoff
- SOURCE: 4kf7ekkgnnca
- FILES: tests/agents/handoff/automatic.cjs
- FILES: tests/agents/handoff/ranking.cjs
- FILES: tests/agents/handoff/AUTOMATIC.md
- FILES: tests/agents/handoff/compare.cjs
- FILES: tests/agents/handoff/COMPARISON.md
- FILES: tests/agents/handoff/automatic.csv
- FILES: tests/agents/handoff/fixed.csv
- VERIFIED: 2026-12-17

Measure whether Lorebin retrieves more relevant notes than automatic search over the same Markdown. Hold reader instructions, access, formatting and context limits constant, and separate retrieval from agent behavior.

## Progress

Both search methods selected the right note first for all four synthetic questions. The two prompts are identical for latency and rollout. Keep those pairs as controls for variation between reader sessions. The new schedule crosses both models with both log conditions on all four questions. It uses the same 24 notes and Git revision as the previous handoff study.

## Findings

All 32 readers recovered the requested measurements. Both engines ranked the right note first for all four questions. In eight pairs with identical prompts, the Lorebin group finished 30.2 seconds sooner. In eight pairs with different prompts it took 12.0 seconds longer. The [comparison](/tests/agents/handoff/COMPARISON.md) shows why the pooled time difference cannot be credited to ranking. In a separate local check on 18 text queries, both found the same 16 targets in the first three results. Lorebin ranked one more target first.

## Verification conditions (2026-12-17T02:11:00.109Z)

- Observed platform: aarch64-macos
- Observed commit: 56819d665314a01a6dafe7ef97d9f9f098c9ad47
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: node=26.13.1
- Supplied input: tests/agents/handoff/automatic.csv
- Supplied input: tests/agents/handoff/fixed.csv
- Supplied input: tests/agents/handoff/compare.cjs
