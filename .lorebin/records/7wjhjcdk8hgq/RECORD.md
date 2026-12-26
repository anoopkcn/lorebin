# Decide whether to raise the JSON output version before the next release

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-26T10:18:45.257Z
- UPDATED: 2026-12-26T10:48:47.046Z
- FILES: src/interfaces/cli/Output.zig
- ACTION: {"id":"7wjhjcdk8hgq","action":"create","statement":"79231a40c1e0756d145a6a23ad13c27e7043a1c80e45ebab632a4d2b0f4ff6ad","created":{"at":"2026-12-26T10:18:45.257Z","actor":"akc"},"data":{}}
- ACTION: {"id":"gkzkf4xz29jx","action":"edit","statement":"cb3f0e6bad9d15055482d7929dd06f5b7b588955c0061a8c4d68dd9dcfe8e38d","created":{"at":"2026-12-26T10:48:47.045Z","actor":"akc"},"data":{}}
- ACTION: {"id":"2y7b853qtvfj","action":"close","statement":"cb3f0e6bad9d15055482d7929dd06f5b7b588955c0061a8c4d68dd9dcfe8e38d","created":{"at":"2026-12-26T10:48:47.045Z","actor":"akc"},"data":{"claim":"c-waam82yt9ff0","result":"completed"}}

JSON output still reports version 3, but commits 0dbeaab and 8282260 changed fields that scripts may read.

- `task_at_report` is now `task_at_save`.
- The prepared handoff command `commands.report` is now `commands.add`, and the available action `report` is now `add`.
- Link changes come from `edit --json`, which lists them under `links`. The old `link --json` output is gone.

A script cannot detect these changes from the version number.

