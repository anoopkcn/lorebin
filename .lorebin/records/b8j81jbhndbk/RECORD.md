# Use task, note, fact and rule for memories and track actions on their timelines

- TYPE: rule
- CREATED: 2026-12-20T19:28:24.458Z
- UPDATED: 2026-12-24T03:19:41.854Z
- FILES: src/model.zig, src/Timeline.zig, skills/lorebin/SKILL.md
- ACTION: {"id":"create","action":"create","revision":"eb0cfaa8476fefad310f73daa3cc040f93ec4f62fe8aed03f901726b8a09c0fc","created":{"at":"2026-12-20T19:28:24.458Z","actor":"akc"},"data":{}}
- EXTENDS: vmy1mygkzpcq+supersedes
- ACTION: {"id":"w4egh52q9q9b","action":"edit","revision":"4aeb7ae39cf02a06b81648f9300a2316142ee1726bacfcad3ca438bb72fd6ada","created":{"at":"2026-12-24T03:19:36.876Z","actor":"akc"},"data":{}}
- EXTENDS: veb50bvwr86k+supersedes
- ACTION: {"id":"gmv7nfp76sgd","action":"edit","revision":"b0558dc7e2c7f85df4ab7d5b471b1e7f0c4ceb26d732e361352e1215412eb152","created":{"at":"2026-12-24T03:19:41.854Z","actor":"akc"},"data":{}}

Use a task for work to do, a note for one event or measurement, a fact for a conclusion or limit, and a rule for a choice the project has approved. Use --data for a JSON object and --context for each condition. Cite the exact evidence with --based-on ID@HASH.

Use list for open tasks and incoming suggestions, list --records for saved knowledge and closed tasks, and list --needs-me for reviews and checks. Plan a check with timeline ID --plan verify --changed tool.zig when the memory has a tool.zig baseline. Supply the current version with list --needs-me --tool zig=VERSION. Record the result as a new note and cite it when completing the action.

## Rationale

The memory describes what the project knows or intends. The timeline keeps the history of that claim and brings it back for review when its assumptions change.
