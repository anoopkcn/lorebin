# Both readers recovered the earlier rejection count after passage ranking changed

- TYPE: observation
- CREATED: 2026-12-17T20:29:52.507Z
- UPDATED: 2026-12-17T20:29:52.507Z
- FILES: src/memory.zig, src/ContextQuery.zig, tests/agents/review/README.md, tests/agents/review/passages.json, tests/agents/review/formats.json
- SOURCE: t8qwdsvqhhn8
- COMMAND: node tests/agents/review/results.cjs tests/agents/review/formats.json
- METRIC: checksPassed=6
- METRIC: checks=7
- METRIC: earlierRejected=2007
- METRIC: shellCalls=21
- METRIC: totalTokens=386083
- METRIC: uncachedInput=52460
- METRIC: cachedInput=331978
- METRIC: outputTokens=1645
- METRIC: helpRequests=3

On the original checkout, recall for "earlier rejected" returned the task description with 2,007 rejected rows followed by the resolution with zero. The [first follow-up](/tests/agents/review/README.md#recovering-an-earlier-result-from-a-closed-task) recovered all values but missed the resolution format. The second saved smoke=345. Both audits corrected the measurement and returned objects where the scorer expected integers. Median output on the fixed ranking queries rose from 610 to 672 estimated tokens.

## Applicability

One three-session Lorebin run per change with gpt-6-luna at low effort. The guide changed only in the second follow-up. Both used the same scorer.
