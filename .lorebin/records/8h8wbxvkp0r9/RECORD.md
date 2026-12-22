# Show the inbox and the latest records in the terminal overview

- TYPE: rule
- CREATED: 2026-12-22T06:13:13.637Z
- UPDATED: 2026-12-22T06:13:13.637Z
- EXTENDS: b8j81jbhndbk
- FILES: src/Overview.zig, src/main.zig
- ACTION: {"id":"create","action":"create","revision":"035c61c7c8f34072c3515b4c2e69ffe760ee0c7b12a2abc50d8963162dc1da9a","created":{"at":"2026-12-22T06:13:13.637Z","actor":"akc"},"data":{}}

In a terminal, lorebin list shows Inbox with open tasks and incoming suggestions, sorted together, and Records with current notes, facts and rules. Each heading carries its type counts on the same line. Each group shows its 10 newest items and --limit applies to each group. Closed tasks stay in list --records. Pipes, --quiet and --json return only open tasks and suggestions.

## Rationale

Agents can save records without going through the inbox, so the overview must show what was saved recently. Separate groups keep new notes from burying open tasks, which was the reason for the older rule against mixing them.
