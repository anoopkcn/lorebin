# Compact recall used 33 shell calls across five engineering sessions

- TYPE: observation
- CREATED: 2026-12-17T13:41:08.524Z
- UPDATED: 2026-12-17T13:41:08.524Z
- FILES: src/memory.zig, tests/agents/lifecycle/run.cjs, tests/agents/lifecycle/results.cjs
- SOURCE: jhdpdt0zfddr
- COMMAND: node tests/agents/lifecycle/run.cjs run "$work/final" new-design
- METRIC: sessionsPassed=5
- METRIC: transferChecksPassed=6
- METRIC: shellCalls=33
- METRIC: failedCalls=2
- METRIC: totalTokens=525828
- METRIC: uncachedInput=58185
- METRIC: outputTokens=3819
- METRIC: seconds=123.626
- METRIC: handoffBytes=5510
- VERIFIED: 2026-12-17

The [benchmark](/tests/agents/lifecycle/README.md) took 123.6 seconds with compact recall, compared with 171.4 seconds in the previous run. Uncached input increased 1.7%. All scored fields passed. Session B also read the Markdown directly, repeated an earlier measurement and failed to save a smoke result using an invalid record type. The final answer gave the right numbers but attached the 11-day wait to the priority setting. The saved rule requires 11 clean days and operations approval to reconsider uniform batching.

## Applicability

One five-session synthetic run using gpt-6-luna at low reasoning effort. Skills were excluded. Both the prompts and the CLI changed.

## Verification conditions (2026-12-17T13:41:08.521Z)

- Observed platform: aarch64-macos
- Observed commit: c45545f46c09b9db87ef8316891133836f2dad85
- Observed local edits: yes
- Supplied input: src/memory.zig
- Supplied input: tests/agents/lifecycle/run.cjs
