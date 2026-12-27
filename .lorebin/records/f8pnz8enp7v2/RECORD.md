# Check whether the new guide wording stops agents from typing search

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T01:23:01.487Z
- UPDATED: 2026-12-27T15:05:22.433Z
- FILES: skills/lorebin/guide.md, benchmark/workflows/fixture.cjs
- BASED-ON: x2fejnpeqnkr
- ACTION: {"id":"f8pnz8enp7v2","action":"create","statement":"0bf4e0df1dd55646df63cc22f5350df1cb3dce993a6df159a5831a39ca307003","created":{"at":"2026-12-27T01:23:01.487Z","actor":"akc"},"data":{}}
- ACTION: {"id":"bpfvrwd7aav5","action":"edit","statement":"b790d09a846eb3a7da13621f83e48a2876d320ae582ea09356f4f2c83b613b20","created":{"at":"2026-12-27T14:52:36.808Z","actor":"akc"},"data":{}}
- ACTION: {"id":"r01eh0nrpn29","action":"close","statement":"b790d09a846eb3a7da13621f83e48a2876d320ae582ea09356f4f2c83b613b20","created":{"at":"2026-12-27T14:52:36.808Z","actor":"akc"},"data":{"claim":"c-amxtj28r0kw0","result":"completed"}}
- ACTION: {"id":"b8a7d7y85fhd","action":"edit","statement":"e56c2655d892dc812db0bbeb0b9ba9ec6ac43d44fe9f0c60cf6da4627ac5beac","created":{"at":"2026-12-27T15:05:22.433Z","actor":"akc"},"data":{}}

The lookup section of the guide used to start with 'Search the symptom' and named recall only later. It now starts with the recall command. The wording is a likely cause of the search attempts, but nothing has confirmed it. On 2026-12-27 the user chose to fix the wording first after asking whether to rename recall to search. If attempts continue, consider accepting search as an alias.

## Resolution

The guide wording did not stop the search attempts. On 2026-12-27 claude-opus-5-6 at medium effort typed 'lorebin search' in 13 of 42 trials of the full benchmark. It was 12 of 76 on 2026-12-26, before the guide changed.

The cause is timing. In raw transcripts the model sends 'search' in the same message as 'lorebin skill', so it has not read the guide yet.

SKILL.md is read before the first command, so it now says 'The search command is lorebin recall'. In a paired test of the fix, observation, limit and decision cases, search attempts fell from 18 of 20 trials to 0 of 20. A search alias was considered and is not needed for this model.

fixture.cjs now passes 'search' to the CLI, which answers with the name of recall. Every trial that tried search went on to run recall.

Limits: one model, one effort level and four cases for the paired test. The trials are in benchmark/runs/agent-rules-2026-12-27, which Git ignores.
