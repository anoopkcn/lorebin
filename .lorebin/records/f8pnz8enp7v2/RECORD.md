# Check whether the new guide wording stops agents from typing search

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-27T01:23:01.487Z
- UPDATED: 2026-12-27T01:23:01.487Z
- FILES: skills/lorebin/guide.md, benchmark/workflows/fixture.cjs
- BASED-ON: x2fejnpeqnkr
- ACTION: {"id":"f8pnz8enp7v2","action":"create","statement":"0bf4e0df1dd55646df63cc22f5350df1cb3dce993a6df159a5831a39ca307003","created":{"at":"2026-12-27T01:23:01.487Z","actor":"akc"},"data":{}}

The lookup section of the guide used to start with 'Search the symptom' and named recall only later. It now starts with the recall command. The wording is a likely cause of the search attempts, but nothing has confirmed it. On 2026-12-27 the user chose to fix the wording first after asking whether to rename recall to search. If attempts continue, consider accepting search as an alias.

## Next step

Let benchmark/workflows/fixture.cjs pass search to the CLI. With the user's approval, rerun the Opus trials and count the attempts.
