# The 889-word workflow guide matched the shorter guide on checks and shell calls

- TYPE: observation
- CREATED: 2026-12-17T19:50:06.136Z
- UPDATED: 2026-12-17T19:50:06.136Z
- FILES: skills/lorebin/SKILL.md, tests/agents/review/workflows.json, tests/agents/review/README.md
- SOURCE: e7wdbw6djw1r
- COMMAND: node tests/agents/review/results.cjs tests/agents/review/workflows.json
- METRIC: checksPassed=6
- METRIC: checks=7
- METRIC: shellCalls=22
- METRIC: totalTokens=400902
- METRIC: uncachedInput=36215
- METRIC: cachedInput=362495
- METRIC: outputTokens=2192

In the [rerun](/tests/agents/review/README.md#rerun-with-examples-organized-by-request), the Lorebin audit saved and shared the correct measurement but returned objects where the scorer expected integers. Deployment checked the policy and searched for duplicates, accepted the measurement and kept the decision pending. The final reader recovered all requested values. Compared with the 495-word guide, total tokens rose 5% and uncached input fell 13%. The two guides ran once each.

## Applicability

One three-session trial for each setup on gpt-6-luna at low effort. The prompt includes the guide and suggests using command help for syntax.
