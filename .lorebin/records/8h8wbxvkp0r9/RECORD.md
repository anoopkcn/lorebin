# Show the inbox and the latest records in the terminal overview

- TYPE: rule
- CREATED: 2026-12-22T06:13:13.637Z
- UPDATED: 2026-12-22T06:13:13.637Z
- EXTENDS: b8j81jbhndbk
- FILES: src/Overview.zig, src/main.zig
- ACTION: {"id":"8h8wbxvkp0r9","action":"create","statement":"276ec3bf59ff9645c42a7599c5996550764df4738750957b4b651dc2b62c1adc","created":{"at":"2026-12-22T06:13:13.637Z","actor":"akc"},"data":{}}

In a terminal, lorebin list shows Inbox with open tasks and incoming suggestions, sorted together, and Records with current notes, facts and rules. Each heading carries its type counts on the same line. Each group shows its 10 newest items and --limit applies to each group. Closed tasks stay in list --records. Pipes, --quiet and --json return only open tasks and suggestions.

## Rationale

Agents can save records without going through the inbox, so the overview must show what was saved recently. Separate groups keep new notes from burying open tasks, which was the reason for the older rule against mixing them.
