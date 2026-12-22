# Sonnet saved findings in 6 of 6 sessions, but the 3 with the hook missed the open task

- TYPE: note
- CREATED: 2026-12-21T21:26:38.472Z
- UPDATED: 2026-12-22T00:46:02.914Z
- TAGS: agents
- FILES: src/skill.zig, skills/lorebin/SKILL.md
- SOURCE: w16tszde0ebn, 86bvg9jrrbz1
- DATA: {"control_correct_fixes":3,"control_found_task":3,"control_loaded_skill":3,"control_saved_finding":3,"control_search_before_code":3,"control_sessions":3,"hook_correct_fixes":3,"hook_found_task":0,"hook_loaded_skill":3,"hook_saved_finding":3,"hook_search_before_code":0,"hook_sessions":3}
- ACTION: {"id":"create","action":"create","revision":"97c5423d23ddb61fe5f1286b1bb1a8b6a1ad0d0f57c4f77cc2a89930461928d3","created":{"at":"2026-12-21T21:26:38.472Z","actor":"akc"},"data":{}}
- REVISITS: w16tszde0ebn
- ACTION: {"id":"tt7na17qgdk2","action":"edit","revision":"2d1070498994c7f543a4e0edabbfeab6ca94379a32acb3ccde599cbe4d4783e5","created":{"at":"2026-12-22T00:46:02.914Z","actor":"akc"},"data":{}}

I repeated the comparison in w16tszde0ebn with `warehouse.sh` from task 86bvg9jrrbz1 after the guide, description and notice began asking agents to save durable findings unprompted. The guide's SHA-256 started with 89e156255a13. Its wording was uncommitted, built on 30f2132.

| Outcome | With hook | Without hook |
| --- | ---: | ---: |
| Sessions | 3 | 3 |
| Loaded the skill as the first tool call | 3 | 3 |
| Searched Lorebin before reading the code | 0 | 3 |
| Found the open task | 0 | 3 |
| Saved a finding | 3 | 3 |
| Saved it on the open task | 0 | 3 |
| Fixed both shipment counts | 3 | 3 |

The sessions with the hook read the code first, then searched for the suspected cause, a missing final newline. The open task describes only the symptom, so recall returned nothing and each session added a separate fact. The controls searched for the reported symptom, found the task and appended the finding.

After these runs the guide and notice were changed to ask for a search by reported symptom before reading the code. That wording has not been measured.

## Method

Claude Code 2.1.354 ran claude-sonnet-5-5 at medium effort on 2026-12-21 with `--setting-sources project --strict-mcp-config --no-session-persistence --permission-mode dontAsk` and an allowlist for file edits, lorebin, python3, git and basic file commands. The run order was hook, control, control, hook, hook, control. No tool call was denied.

## Limits

This covers one client, one model, one synthetic bug and three sessions per group. It does not show that the hook itself caused the late search. The allowlist and Claude Code version differ from the earlier run.
