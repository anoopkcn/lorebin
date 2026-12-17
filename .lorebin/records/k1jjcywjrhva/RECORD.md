# A verified finding saved 344 ticks when the replay measured 345

- TYPE: finding
- CREATED: 2026-12-17T03:23:36.923Z
- UPDATED: 2026-12-17T03:23:36.923Z
- FILES: tests/agents/lifecycle/results.json, tests/agents/lifecycle/README.md
- SOURCE: xs01neg1xbv0
- VERIFIED: 2026-12-17

The [saved handoff](/tests/agents/lifecycle/results.json#L683) was wrong even though the agent passed every engineering and transfer check. The next reader needed the earlier canary result, so the mistake did not lower its score. Compare stored claims with the output that supports them when assessing memory quality.

## Applicability

One five-session synthetic sender run with gpt-6-luna on the new-design working tree.

## Evidence

Session D wrote 344 in the same shell call that ran the replay. The captured output and final answer showed 345. The finding carried a verification date, driver version and input path.

## Recheck when

Repeat with independent workloads and an attached replay result before attributing any difference to the memory system.

## Verification conditions (2026-12-17T03:23:36.918Z)

- Observed platform: aarch64-macos
- Observed commit: 63e1489bc022c339a546b6c9fe6dfebaa6d421de
- Observed local edits: yes
- Supplied input: tests/agents/lifecycle/results.json
