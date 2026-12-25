# Implement the approved agent commands, standalone queue and shared authority

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T18:54:45.207Z
- UPDATED: 2026-12-18T19:32:24.319Z
- FILES: src/main.zig, tests
- BASED-ON: pf6jht80t6f0
- ACTION: {"id":"jzn7581t6yg4","action":"create","statement":"43d27daadc0593ac0f7923bf8bafdaabbeee6221d132198e954140722f54c92c","created":{"at":"2026-12-18T18:54:45.207Z"},"data":{}}
- ACTION: {"id":"import-jzn7581t6yg4","action":"close","statement":"43d27daadc0593ac0f7923bf8bafdaabbeee6221d132198e954140722f54c92c","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

Replace the CLI vocabulary, implement durable coordination and project sharing, and test the complete workflows.

## Resolution

Implemented the new commands, coordination, revision history, evidence queries, drafts, shared host and client. Verified local and shared workflows, failure recovery and retrieval experiments.
