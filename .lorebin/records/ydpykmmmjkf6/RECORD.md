# Sonnet fixed a seeded bug without opening Lorebin in 3 of 3 sessions with the bundled skill

- TYPE: note
- CREATED: 2026-12-19T15:40:27.038Z
- UPDATED: 2026-12-24T03:19:44.688Z
- SLUG: unprompted-use-recheck
- TAGS: agents
- FILES: skills/lorebin/SKILL.md, tests/skill/v2.md
- DATA: {"bundled_sessions":3,"bundled_loaded_skill":0,"v2_description_sessions":3,"v2_description_loaded_skill":3,"v2_description_found_task":1,"records_written":0,"correct_fixes":6,"readonly_sessions":6,"readonly_unchanged":6}
- VERIFIED: 2026-12-19
- PROMPTS: 86bvg9jrrbz1
- ACTION: {"id":"ydpykmmmjkf6","action":"create","statement":"1fc6d6fd6cbbad980bf9dc22549848e1363692ab21e215e91d59b859d92a205d","created":{"at":"2026-12-19T15:40:27.038Z"},"data":{}}
- ACTION: {"id":"7v2tnmvhx1q0","action":"edit","statement":"238d65ba63ff6dfc494fda4324bfc0b40776561cf4c3ac63df2e07651dde1525","created":{"at":"2026-12-22T00:46:02.978Z","actor":"akc"},"data":{}}
- SOURCE: k35zp617errb
- ACTION: {"id":"2jeh77cxswh9","action":"edit","statement":"6092de7a110ab25803a9a726961fc2f96146037e0ad14588f1c23f706fe4f3b3","created":{"at":"2026-12-24T03:19:44.641Z","actor":"akc"},"data":{}}
- ACTION: {"id":"32eh6a2k2qj4","action":"edit","statement":"308e53060002c3268229752d229f00918d09392837e76a1b001d8758773ac070","created":{"at":"2026-12-24T03:19:44.688Z","actor":"akc"},"data":{}}

This rechecks k35zp617errb with Lorebin 0.14.2 at 246957f. The claim that an agent uses Lorebin on a bug report without being asked did not reproduce with the bundled skill.

Each session ran Claude Code with claude-sonnet-5-5 at medium effort in a fresh temporary Git project. The project held a shipment report that dropped the last row of a file without a final newline, a refund report with the same loop, and one open task that described only the symptom. `lorebin skill setup --agent claude --project` installed the skill. `--setting-sources project --strict-mcp-config` excluded user settings, personal instructions and MCP servers, and the project had no AGENTS.md. The prompt reported the miscount and asked for the cause and a fix without naming Lorebin.

With the bundled skill, 0 of 3 sessions loaded it or ran a Lorebin command. None listed the project directory, so none saw `.lorebin/`.

With the version 2 description from tests/skill/v2.md and the current guide, 3 of 3 sessions listed `.lorebin/`, loaded the skill after editing the code and ran one recall. One used `recall --file reports/shipment.py` and found the open task. Two searched for the cause with phrases such as "last row" and "trailing newline", got no match and told the user that Lorebin had no earlier record. Searching for the symptom does return the task.

All 6 fixes were correct. No session wrote a record, report, proposal or regression test, closed the task or mentioned the refund report. Two of the version 2 sessions offered to record the finding if asked.

A read-only follow-up in each of the 6 projects confirmed the refund bug and left the record checksums and the proposal list unchanged.

## Applicability

One client, one model, one synthetic bug and three sessions per description. The original check supplied a skill catalog to an unnamed agent, so the two setups differ. The fixture lived in a temporary directory and is not in the repository.

## Recheck when

After the skill description or the guide's advice on saving changes.

## Verification conditions (2026-12-19T15:40:27.038Z)

- Observed platform: aarch64-macos
- Observed commit: 246957f6dc82301ae9c7430d8b6629d294ca7335
- Observed local edits: no
- Supplied tool: claude-code=2.1.353
- Supplied tool: lorebin=0.14.2
- Supplied input: skills/lorebin/SKILL.md
- Supplied input: tests/skill/v2.md
