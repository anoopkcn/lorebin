# Two readers recovered the rule for reconsidering uniform batching

- TYPE: observation
- CREATED: 2026-12-17T13:59:17.713Z
- UPDATED: 2026-12-17T13:59:17.713Z
- FILES: tests/agents/lifecycle/case.cjs, tests/agents/lifecycle/run.cjs, src/memory.zig
- SOURCE: zeb4y5ktpvbz
- COMMAND: node tests/agents/lifecycle/run.cjs run "$work/live" new-design
- METRIC: sessionsPassed=2
- METRIC: transferChecksPassed=4
- METRIC: interpretationPassed=1
- METRIC: shellCalls=38
- METRIC: totalTokens=582586
- METRIC: uncachedInput=72134
- METRIC: outputTokens=3351

The [final reader](/tests/agents/lifecycle/case.cjs) correctly said that 11 clean days and operations approval permit a review of uniform batching. Session C skipped the driver upgrade. D used a smoke result in place of the missing canary and left competing choices. Replaying that checkout after the conflict fix showed both IDs even with recall limited to one result. A separate reader with a complete handoff recovered all settings and the review rule. It also searched .lorebin directly, so the CLI contribution cannot be isolated.

## Applicability

One five-session run with gpt-6-luna at low effort. The metrics exclude a separate reader using a scripted handoff.
