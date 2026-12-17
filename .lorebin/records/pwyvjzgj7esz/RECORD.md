# Compare automatic Lorebin and Markdown ranking with identical reader tools

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-17T02:00:31.738Z
- UPDATED: 2026-12-17T02:03:39.474Z
- SLUG: automatic-handoff
- SOURCE: 4kf7ekkgnnca
- FILES: tests/agents/handoff/automatic.cjs
- FILES: tests/agents/handoff/ranking.cjs
- FILES: tests/agents/handoff/AUTOMATIC.md

Measure whether Lorebin retrieves more relevant notes than automatic search over the same Markdown. Hold reader instructions, access, formatting and context limits constant, and separate retrieval from agent behavior.

## Progress

Both search methods selected the right note first for all four synthetic questions. The two prompts are identical for latency and rollout. Keep those pairs as controls for variation between reader sessions. The new schedule crosses both models with both log conditions on all four questions. It uses the same 24 notes and Git revision as the previous handoff study.
