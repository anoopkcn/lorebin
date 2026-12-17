# Five fresh sessions recovered the incident and canary measurements

- TYPE: observation
- CREATED: 2026-12-17T13:02:20.409Z
- UPDATED: 2026-12-17T13:02:20.409Z
- FILES: tests/agents/lifecycle/run.cjs, tests/agents/lifecycle/case.cjs, tests/agents/lifecycle/results.cjs, src/main.zig
- SOURCE: xs01neg1xbv0
- COMMAND: node tests/agents/lifecycle/run.cjs run "$work/live" new-design
- METRIC: sessionsPassed=5
- METRIC: transferChecksPassed=6
- METRIC: shellCalls=42
- METRIC: handoffBytes=4915
- METRIC: seconds=171.4
- VERIFIED: 2026-12-17

The [runner](/tests/agents/lifecycle/run.cjs) asked writers to check saved measurements and named the canary for later readers. The first and third sessions saved observations before their traces expired. The final reader recovered the 4,865-tick incident result, the 5,720-tick canary result and the 16/4 split policy. The deployed smoke replay and its saved observation both showed 345 ticks. The prompts and CLI changed together, so this run cannot isolate their effects.

## Applicability

One synthetic five-session run on new-design with gpt-6-luna at low reasoning effort. The runner excluded skills.

## Verification conditions (2026-12-17T13:02:20.408Z)

- Observed platform: aarch64-macos
- Observed commit: c45545f46c09b9db87ef8316891133836f2dad85
- Observed local edits: yes
- Supplied input: tests/agents/lifecycle/run.cjs
- Supplied input: tests/agents/lifecycle/case.cjs
