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
- ACTION: {"id":"create","action":"create","revision":"1fc6d6fd6cbbad980bf9dc22549848e1363692ab21e215e91d59b859d92a205d","created":{"at":"2026-12-19T15:40:27.038Z"},"data":{}}
- ACTION: {"id":"7v2tnmvhx1q0","action":"edit","revision":"dbff70003a9f85fec126d6b4cce9cd9b8ebf5623b6cc5739089fcfcefb18b0e7","created":{"at":"2026-12-22T00:46:02.978Z","actor":"akc"},"data":{}}
- SOURCE: k35zp617errb
- ACTION: {"id":"2jeh77cxswh9","action":"edit","revision":"8ab49dc861b563f60f533fdeb62fe27eefe711a80631f43a5bec227aaacf3b3b","created":{"at":"2026-12-24T03:19:44.641Z","actor":"akc"},"data":{}}
- ACTION: {"id":"32eh6a2k2qj4","action":"edit","revision":"95df4e8560b8c8d7abe7c693d6ed6c96ae80da25ba25f619a5f9086084dcea68","created":{"at":"2026-12-24T03:19:44.688Z","actor":"akc"},"data":{}}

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
