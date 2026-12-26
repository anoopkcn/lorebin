# Rerun the agent workflow benchmark with the simplified commands

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-26T10:18:45.270Z
- UPDATED: 2026-12-26T10:18:45.270Z
- FILES: benchmark/workflows/fixture.cjs
- REQUIRES: rcvvdh4q8c0k
- ACTION: {"id":"3xxx8e3xq2pt","action":"create","statement":"cad1f74167dc86b928c3b3ea4748f36905da4e8c4a9a9237d8c986c85e3b246d","created":{"at":"2026-12-26T10:18:45.270Z","actor":"akc"},"data":{}}

Commits 0dbeaab, 21f8a17 and 8282260 replaced `report`, `draft`, `link` and `unlink` with options on `add`, `edit` and `remove`. The offline tests pass, but no live agent has been measured with the new commands.

The live run uses an OpenAI key and costs money. Run it after the guide covers connected projects, so that one run measures both changes.

## Next step

Ask the user to approve the API cost, then run benchmark/workflows/run.cjs with the current guide.
