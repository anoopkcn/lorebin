# Have agents record findings and suggest follow-ups without a reminder

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T15:37:37.635Z
- TAGS: agents
- FILES: skills/lorebin/SKILL.md, src/skill.zig, build.zig, skills/stubs/v1.md, tests/skill.sh, README.md, website/docs/index.html
- VERIFIED: 2026-12-14
- SOURCE: 9k6z37nwht8a, gsjew4a92bjr
- ACTION: {"id":"k35zp617errb","action":"create","statement":"a0ccbf725eb207b9c475e31a440ae254d295dbc29ab8d3580831bfe28c4595fd","created":{"at":"2026-12-14T15:37:37.635Z"},"data":{}}
- ACTION: {"id":"import-k35zp617errb","action":"close","statement":"a0ccbf725eb207b9c475e31a440ae254d295dbc29ab8d3580831bfe28c4595fd","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Symptoms

The user has to ask at the end of a session whether anything is worth saving or suggesting to Lorebin.

## Findings

Agents can use the installed description to decide whether to load the guide. In Lorebin 0.4.4 the guide explained what belonged in a record but gave no point at which to check for findings. It treated the local inbox as optional even when the agent had concrete evidence worth reviewing.

Changing the description changes every installed skill file. The installer needs the exact previous file to distinguish an upgrade from a local edit.

## Resolution

The skill description covers investigations, changes and handoffs in projects with `.lorebin/` even when the user does not mention Lorebin. The guide uses `lorebin project info` to find the project from a subdirectory without relying on project instructions. It asks agents to review findings before a handoff or final reply, check records and the inbox for duplicates, and save useful evidence or leave a local suggestion. Read-only requests leave both untouched.

The installer recognizes the original unversioned file and the 477-byte version 1 file. Setup upgrades either to version 2 only on an exact match.

## Verification

In a temporary project, an independent agent received a shipment report bug without a request to use Lorebin. It found the existing task, recorded how a missing final newline caused data loss and closed the task with a regression check. It left one pending suggestion about a similar loop in the refund report. A read-only follow-up confirmed the second bug. The record checksum and inbox JSON stayed unchanged.

The check supplied the local skill catalog. It did not test discovery in each supported agent. On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites, smoke test and skill validator passed. The upgrade tests cover both previous versions and preserve edited copies.

The agent had no `AGENTS.md`. A separate test with only a personal skill installation loaded the guide and found the checkout from a subdirectory. Outside the checkout, `lorebin project info` returned exit code 3 and left the directory uninitialized.
