# Use task, note, fact and rule for memories and track actions on their timelines

- TYPE: rule
- CREATED: 2026-12-20T19:28:24.458Z
- UPDATED: 2026-12-24T03:19:41.854Z
- FILES: src/model.zig, src/Timeline.zig, skills/lorebin/SKILL.md
- ACTION: {"id":"b8j81jbhndbk","action":"create","statement":"c253e2b8379c54a7e8aeb5c64d2c7059e91029a319b912a88efa8a1185a94e93","created":{"at":"2026-12-20T19:28:24.458Z","actor":"akc"},"data":{}}
- EXTENDS: vmy1mygkzpcq+supersedes
- ACTION: {"id":"w4egh52q9q9b","action":"edit","statement":"485b519e4852bbc0f48ec61aad64ce8d8c55ff6d78408eb40b19d68801398c79","created":{"at":"2026-12-24T03:19:36.876Z","actor":"akc"},"data":{}}
- EXTENDS: veb50bvwr86k+supersedes
- ACTION: {"id":"gmv7nfp76sgd","action":"edit","statement":"72a6be0e9d4b2c35d14fbdefa73102033ac3b046985b122ba8ce79c91c3c4b44","created":{"at":"2026-12-24T03:19:41.854Z","actor":"akc"},"data":{}}

Use a task for work to do, a note for one event or measurement, a fact for a conclusion or limit, and a rule for a choice the project has approved. Use --data for a JSON object and --context for each condition. Cite the exact evidence with --based-on ID@HASH.

Use list for open tasks and incoming suggestions, list --records for saved knowledge and closed tasks, and list --needs-me for reviews and checks. Plan a check with timeline ID --plan verify --changed tool.zig when the memory has a tool.zig baseline. Supply the current version with list --needs-me --tool zig=VERSION. Record the result as a new note and cite it when completing the action.

## Rationale

The memory describes what the project knows or intends. The timeline keeps the history of that claim and brings it back for review when its assumptions change.
