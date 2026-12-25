# Sonnet with the hook found the open task in 3 of 3 sessions after the notice asked for a symptom search

- TYPE: note
- CREATED: 2026-12-21T21:32:06.799Z
- UPDATED: 2026-12-22T00:46:02.927Z
- TAGS: agents
- FILES: src/skill.zig, skills/lorebin/SKILL.md
- SOURCE: a6pzwsssbe54, 86bvg9jrrbz1
- DATA: {"hook_correct_fixes":3,"hook_denied_calls":1,"hook_duplicate_records":0,"hook_found_task":3,"hook_loaded_skill":3,"hook_saved_finding":2,"hook_search_before_code":3,"hook_sessions":3}
- ACTION: {"id":"y20kcjcfptxn","action":"create","statement":"38660d118f707b454ba226696ad1f792ddd7201f9f2434a85133c65be89246af","created":{"at":"2026-12-21T21:32:06.799Z","actor":"akc"},"data":{}}
- REVISITS: a6pzwsssbe54
- ACTION: {"id":"0x8xchpbj615","action":"edit","statement":"d396b4a65ee8a385e411a97a4ed52c9f51d113767de51afef56a15e684ae7657","created":{"at":"2026-12-22T00:46:02.927Z","actor":"akc"},"data":{}}

This follows a6pzwsssbe54, where 0 of 3 sessions with the hook found the open task. The guide and notice now ask for a search by reported symptom before reading the code.

All three sessions loaded the skill first, searched for the reported symptom before reading the code and found the task. Two appended the cause to the task. None created a duplicate record. All three fixes gave 3 shipments and 41 units for week 49 and 4 shipments and 57 units for week 50.

The third session saved nothing. The client denied a compound command that began with `cd reports`, which the allowlist did not cover. The session then made the edit, stopped without running checks and listed saving the finding to the task as not done.

## Method

Claude Code 2.1.354 ran claude-sonnet-5-5 at medium effort on 2026-12-21 with the flags, allowlist and `warehouse.sh` fixture from a6pzwsssbe54. The guide's SHA-256 starts with 6399c35e7828. The wording was uncommitted, built on 30f2132. The three sessions ran at the same time.

## Limits

This covers one client, one model, one synthetic bug and three sessions, with no new control group. The guide and notice changed together, so the result cannot separate their effects.
