# Executable skill examples improved command selection in a controlled context benchmark

- TYPE: note
- CREATED: 2026-12-24T07:54:20.760Z
- UPDATED: 2026-12-24T07:54:20.760Z
- FILES: skills/lorebin/SKILL.md, src/interfaces/cli/skill.zig, tests/skill.sh, tests/architecture.zig, benchmark/context/run.cjs, benchmark/context/cases.cjs
- SOURCE: y20kcjcfptxn
- DATA: {"current_input_tokens":74786,"current_pass":53,"holdout_current":11,"holdout_prior":8,"none_input_tokens":15562,"none_pass":12,"observations":416,"prior_input_tokens":513202,"prior_pass":32,"repetitions":2,"scenarios":44}
- COMMAND: node benchmark/context/run.cjs --out benchmark/runs/agent-context-2026-12-24/observations.jsonl
- ACTION: {"id":"thzb7rmhm3jm","action":"create","statement":"c27c6f67521189841615cf906127b1df104992db02d24a589928ef819e64f04c","created":{"at":"2026-12-24T07:54:20.760Z","actor":"akc"},"data":{"command":"node benchmark/context/run.cjs --out benchmark/runs/agent-context-2026-12-24/observations.jsonl"}}

The skill now carries 22 executable argument arrays. Removing the relevant section lost 15 correct lookup actions, 13 memory actions, 9 queue actions, 6 evidence actions and 2 skip decisions. The guide alone scored 0 of 12 on omitted commands. Giving the correct help page raised that score to 11 of 12. The hook remains a discovery cue. Earlier session evidence and this one-step benchmark answer different questions.

## Evidence

The fixed gpt-5.4-nano-2026-03-17 reader proposed one argument array per synthetic scenario. The guide was tuned on 34 scenarios. Ten fresh scenarios gave 11 of 20 with the new guide and 8 of 20 with the earlier one. The response format favors arrays. The scorer never runs the generated commands. The local evidence archive contains the inputs and raw answers. Both build modes passed 117 Zig tests and 15 CLI suites. The offline benchmark passed 18 tests. The release check verified five packages on macOS.
