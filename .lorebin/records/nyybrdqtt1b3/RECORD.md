# Explicit queue examples still helped agents finish tasks with prepared handoff commands

- TYPE: note
- CREATED: 2026-12-24T09:06:02.546Z
- UPDATED: 2026-12-24T09:06:02.546Z
- FILES: skills/lorebin/SKILL.md, src/interfaces/cli/browse.zig, src/interfaces/cli/work.zig, tests/skill.sh
- SOURCE: 7cw2cjfcs0mc
- DATA: {"examples":46,"original_sha256":"dd0f8ab093dde9a6784a13845e3441e22862d85cef678f5e2003f117e254bd23","pairs":54,"reworded_sha256":"e19427d4341f9a8ad7c791a26dfe7feb87b9053df66ba56dc76ed2e51cfaf304","shorter":41}
- COMMAND: node benchmark/runs/skill-handoff-2026-12-24/report.cjs
- ACTION: {"id":"nyybrdqtt1b3","action":"create","statement":"e2c3a4eac9c62b50eb2c1d9ca593f300b5c547093a4f6e1d53a0d825c6fb1bbd","created":{"at":"2026-12-24T09:06:02.546Z","actor":"akc"},"data":{"command":"node benchmark/runs/skill-handoff-2026-12-24/report.cjs"}}

Keep the claim, report and finish examples in the guide. On a CLI that supplied prepared commands to both guides, the guide with the examples passed 46 of 54 runs. The shorter guide passed 41. It passed none of the six completion trials. It recovered five lost replies compared with three for the guide with examples. The installed guide combines explicit commands and the clearer replay instruction. Its score is unknown. A report receipt now distinguishes the saved note from the open task and provides a command to refresh the handoff.

## Evidence

The comparison ran 108 trials on gpt-5.4-mini-2026-03-17 and gpt-5.4-nano-2026-03-17. Each model saw nine synthetic tasks twice and reworded requests once per guide. The explicit examples won nine pairs and lost four. They passed all six patch reviews, four of six completions and triggered two blocked writes. The shorter guide triggered one blocked write. This comparison measures whole guides. It does not isolate a particular sentence or the effect of the new CLI. The final guide and task snapshot were checked locally after the trial cap. The raw traces, three guides and report are in benchmark/runs/skill-handoff-2026-12-24/.
