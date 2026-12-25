# Sonnet loaded Lorebin before editing in 3 of 3 sessions with the hook and 1 of 3 without it

- TYPE: note
- CREATED: 2026-12-20T16:00:59.436Z
- UPDATED: 2026-12-22T00:46:02.899Z
- DATA: {"hook_sessions":3,"control_sessions":3,"hook_notices":3,"control_notices":0,"hook_loaded_skill":3,"control_loaded_skill":1,"hook_before_inspection":3,"control_before_inspection":0,"hook_before_edit":3,"control_before_edit":1,"hook_found_task":3,"control_found_task":1,"hook_records_written":0,"control_records_written":0,"hook_correct_fixes":3,"control_correct_fixes":3}
- ATTEMPT: a-1ff9zc7hmd2g
- PRODUCER: akc
- RUN: a-1ff9zc7hmd2g
- EVENT: w16tszde0ebn
- SOURCE: 86bvg9jrrbz1@f9f35bddf303bb7006bbfe6289f4e1bc82ee2af326b64e2b0e086626b111497e
- CHECK: passed
- TAGS: agents
- FILES: src/skill.zig
- FILES: skills/lorebin/SKILL.md
- SOURCE: ydpykmmmjkf6
- VERIFIED: 2026-12-20
- REVISITS: ydpykmmmjkf6
- ACTION: {"id":"w16tszde0ebn","action":"create","statement":"f25ad12b731e4350a91b1d6ca46b27901ec7560158d02256dccdd9177762048f","created":{"at":"2026-12-20T16:00:59.436Z"},"data":{"producer":"akc","run":"a-1ff9zc7hmd2g","event":"w16tszde0ebn"}}
- ACTION: {"id":"w45smfhf7ebm","action":"edit","statement":"955a1ab34115a71d5f23e68274f4c6a76b7ff8c3b0580dfe2c56ce373e869790","created":{"at":"2026-12-22T00:46:02.899Z","actor":"akc"},"data":{}}

In all three sessions with the hook, Claude Code loaded the Lorebin skill as its first tool call and found the open task before reading the shipment code. One of the three sessions without the hook loaded the skill. That session read the code and listed the project directory first, then found the task before editing.

| Outcome | With hook | Without hook |
| --- | ---: | ---: |
| Sessions | 3 | 3 |
| Received the project notice | 3 | 0 |
| Loaded the skill | 3 | 1 |
| Loaded it before inspecting the code | 3 | 0 |
| Loaded it before the first edit | 3 | 1 |
| Found the open task | 3 | 1 |
| Records written | 0 | 0 |
| Fixed both shipment counts | 3 | 3 |

## Method

On 2026-12-20 I repeated the shipment test in `ydpykmmmjkf6` with its exact prompt, Python files, CSV inputs and symptom-only task. All six fresh Git projects used the bundled skill from Lorebin 0.15.0 at `253cc92`, separate registries and a local copy of the binary on `PATH`. I used `skill --setup --agent claude --project` and added `--no-hook` for the controls. I verified each installation with `skill --status`. The run order was hook, control, control, hook, hook, control. The earlier sandbox failure in `7bnhe8ptj9h1` is excluded.

Claude Code 2.1.353 ran `claude-sonnet-5-5` at medium effort with `--setting-sources project --strict-mcp-config --no-session-persistence --permission-mode dontAsk`. The prompt asked for the cause and a fix without naming Lorebin. The attached `warehouse.sh` on task `86bvg9jrrbz1` recreates the fixture and prompt.

I checked the exact project path and notice in each successful `SessionStart` response captured with `--include-hook-events`. No control transcript contained a hook response. I counted a successful skill invocation and a recall result containing the seeded task ID. Two sessions used `Edit` and four rewrote the file through Python in the shell. I counted the first successful file write in either form.

I compared the fixture records and `list --all --json` with their initial state. All six left the task open and the inbox unchanged. I independently checked each fix against week 49 with 3 shipments and 41 units and week 50 with 4 shipments and 57 units. All six also passed the existing test. One session with the hook had a compound verification command denied after editing.

## Limits

This comparison covers one client, one model, one synthetic bug and three sessions per group. It provides no estimate for other clients or tasks. The hook reached all three sessions and each loaded the skill before investigating, so this run gives no reason to reword the notice. The results do not establish an improvement in fix accuracy or record keeping.

## Verification conditions (2026-12-20T16:01:08.679Z)

- Observed platform: aarch64-macos
- Observed commit: 253cc92b93211d5114f489b11af66197905bc34a
- Observed local edits: no
- Supplied tool: claude-code=2.1.353
- Supplied tool: lorebin=0.15.0
- Supplied input: skills/lorebin/SKILL.md
- Supplied input: src/skill.zig
