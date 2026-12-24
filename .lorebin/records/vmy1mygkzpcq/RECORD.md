# Save measurements as observations and link findings to their evidence

- TYPE: rule
- CREATED: 2026-12-20T04:06:14.352Z
- UPDATED: 2026-12-24T03:19:41.895Z
- FILES: src/model.zig, skills/lorebin/SKILL.md
- SOURCE: c8jpvx35wx5f
- EXTENDS: 21sxdh72g88y+supersedes
- ACTION: {"id":"create","action":"create","revision":"3adb343bcfc95577738ffc059ee0c84e47ed80989e51500aabe794d21389b426","created":{"at":"2026-12-20T04:06:14.352Z"},"data":{}}
- ACTION: {"id":"w0pdc364hag6","action":"edit","revision":"aba21e45c7bead5bc4210c63f0d93fca05d570e15acd5f85a7445712b5295b13","created":{"at":"2026-12-24T03:19:41.895Z","actor":"akc"},"data":{}}

Use `lorebin add TITLE --type observation` for a measurement or event. A metric, command or producer also selects an observation when the type is omitted. Record units, conditions and the actual result. When a measurement belongs to a claimed attempt, use `report CLAIM` to attach it to the task. The tool that runs the check remains responsible for running and comparing experiments.

Use `add TITLE --type finding` to explain what the evidence means. Link it with `--based-on ID`. Use a decision for an approved choice and a constraint for a rule that limits it. Keep unfinished work in the inbox.

## Rationale

Separating measurements from conclusions lets people and agents recheck the evidence when conditions change. Start with `recall --brief QUERY` for a question or `search --brief QUERY` for a text match. Read `show ID --full` when the summary leaves out a condition, value or limitation.
