# Each review session used the compact help reference once

- TYPE: observation
- CREATED: 2026-12-17T20:12:03.392Z
- UPDATED: 2026-12-17T20:12:03.392Z
- FILES: tests/agents/review/all.json, tests/agents/review/README.md, skills/lorebin/SKILL.md, src/help.zig
- SOURCE: r5txge0hebh3
- COMMAND: node tests/agents/review/results.cjs tests/agents/review/all.json
- METRIC: checksPassed=5
- METRIC: checks=7
- METRIC: helpRequests=3
- METRIC: shellCalls=20
- METRIC: totalTokens=393976
- METRIC: uncachedInput=43799
- METRIC: cachedInput=348517
- METRIC: outputTokens=1660

In the [compact help trial](/tests/agents/review/README.md#one-help-lookup-per-session), help requests fell from 12 to 3. Total tokens fell 2% and uncached input rose 21%. The agent saved and shared the measurement but again reported the costs as objects instead of integers. The final reader confused the earlier rejection count with the smoke result. Both readers distinguished the approved limit from the proposal. This trial changed the prompt, guide and CLI together.

## Applicability

One three-session Lorebin trial with gpt-6-luna at low effort. The guide recommends one help lookup and the prompt no longer suggests individual command help.
