# Write one shared Lorebin skill for coding agents

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T05:23:00.112Z
- TAGS: agents
- FILES: skills/lorebin/SKILL.md, README.md
- VERIFIED: 2026-12-12
- ACTION: {"id":"weqyvgqnnzv9","action":"create","statement":"59882f52a96758578414f2579f0de8b76730e249cdbb2a4a0e7736bb46f103d6","created":{"at":"2026-12-12T05:23:00.112Z"},"data":{}}
- ACTION: {"id":"import-weqyvgqnnzv9","action":"close","statement":"59882f52a96758578414f2579f0de8b76730e249cdbb2a4a0e7736bb46f103d6","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

The shared `skills/lorebin/SKILL.md` teaches agents to use the current CLI for lookup, task tracking, writing searchable records, safe edits and handoffs. The README links to the skill. The skill is self-contained and requires no MCP server.

The skill recommends writing symptoms in the words someone might use before learning the cause. Both `Symptoms` and `Cause` are searchable. For a useful handoff, agents should also put their latest conclusion under a heading that `resume` reads.

## Verification

The skill-creator validator accepted the skill. In a temporary project containing a copy of the `tests/zenv` records, I ran the skill's search examples with Lorebin 0.1.1. A task with the example symptom ranked first for `context "second copy"`. A later `Cause` section left the `Findings` summary intact. The verification text and next action appeared in `resume --json`.

After a revision-checked append, closing with the old revision exited with code 5. The linked note appeared in `ref`. Removing the completed next step and closing the task cleared the handoff instruction and made its dependent task ready. `doctor` passed. All seven steps of `zig build test --summary all` succeeded. I tested the commands directly without installing the skill in an agent profile.
