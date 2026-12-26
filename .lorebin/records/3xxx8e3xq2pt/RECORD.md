# Rerun the agent workflow benchmark with the simplified commands

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-26T10:18:45.270Z
- UPDATED: 2026-12-26T11:04:10.423Z
- FILES: benchmark/workflows/fixture.cjs
- REQUIRES: rcvvdh4q8c0k
- ACTION: {"id":"3xxx8e3xq2pt","action":"create","statement":"cad1f74167dc86b928c3b3ea4748f36905da4e8c4a9a9237d8c986c85e3b246d","created":{"at":"2026-12-26T10:18:45.270Z","actor":"akc"},"data":{}}
- ACTION: {"id":"yxftcw549har","action":"edit","statement":"ddd93fc92320dae43b9919622ff21cbed72ba6e4fc8d027a6f0585ec989f5f93","created":{"at":"2026-12-26T10:29:03.945Z","actor":"akc"},"data":{}}
- ACTION: {"id":"gtkm4m59s1rx","action":"edit","statement":"c2db7aa36861275e848e053138a3d77ce04138285ab369ac5b60b71cc3759042","created":{"at":"2026-12-26T10:48:47.098Z","actor":"akc"},"data":{}}
- ACTION: {"id":"160k60wyfw5p","action":"edit","statement":"650fadf017eb9fb62d2f69e06a360ced4b2dc668b217934fa46ba52b8c00115c","created":{"at":"2026-12-26T11:04:10.423Z","actor":"akc"},"data":{}}
- ACTION: {"id":"sb0bbcrqyhm8","action":"close","statement":"650fadf017eb9fb62d2f69e06a360ced4b2dc668b217934fa46ba52b8c00115c","created":{"at":"2026-12-26T11:04:10.423Z","actor":"akc"},"data":{"claim":"c-61cxjfnnse9s","result":"completed"}}

Commits 0dbeaab, 21f8a17 and 8282260 replaced `report`, `draft`, `link` and `unlink` with options on `add`, `edit` and `remove`. The offline tests pass, but no live agent has been measured with the new commands.

The live run uses an OpenAI key and costs money. Run it after the guide covers connected projects, so that one run measures both changes.

## Findings

No benchmark case counts typed links or checks that they are true. Commit 0112b6f prints each link as a sentence, so add a case that measures both before the live run.

## Progress

The `link` case in benchmark/workflows/fixture.cjs now counts typed links and false ones. A task opened because of a note must be traceable to that note without the false link 'task produces note'. The scripted tests pass. No live agent has run it.

Planned comparison: run the 18 shared cases with a 0.21.0 build from its own checkout, and all 20 cases with the new build, both with --paired and one repeat. That is 152 trials on two models. With 25,000 input tokens per trial, estimated offline from scripted calls, the cost is about 2 US dollars. It stays under 5 even if every trial uses all eight calls. Prices were checked on 2026-12-26.
