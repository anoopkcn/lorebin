# Decide whether to raise the JSON output version before the next release

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-26T10:18:45.257Z
- UPDATED: 2026-12-26T10:18:45.257Z
- FILES: src/interfaces/cli/Output.zig
- ACTION: {"id":"7wjhjcdk8hgq","action":"create","statement":"79231a40c1e0756d145a6a23ad13c27e7043a1c80e45ebab632a4d2b0f4ff6ad","created":{"at":"2026-12-26T10:18:45.257Z","actor":"akc"},"data":{}}

JSON output still reports version 3, but commits 0dbeaab and 8282260 changed fields that scripts may read.

- `task_at_report` is now `task_at_save`.
- The prepared handoff command `commands.report` is now `commands.add`, and the available action `report` is now `add`.
- Link changes come from `edit --json`, which lists them under `links`. The old `link --json` output is gone.

A script cannot detect these changes from the version number.

## Next step

Choose between keeping version 3 and raising json_version, then describe the changes in the release notes.
