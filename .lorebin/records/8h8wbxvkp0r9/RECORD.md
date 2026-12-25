# Show the inbox and the latest records in the terminal overview

- TYPE: rule
- CREATED: 2026-12-22T06:13:13.637Z
- UPDATED: 2026-12-25T22:27:01.391Z
- EXTENDS: b8j81jbhndbk
- FILES: src/Overview.zig, src/main.zig
- ACTION: {"id":"8h8wbxvkp0r9","action":"create","statement":"276ec3bf59ff9645c42a7599c5996550764df4738750957b4b651dc2b62c1adc","created":{"at":"2026-12-22T06:13:13.637Z","actor":"akc"},"data":{}}
- ACTION: {"id":"rdrjfyn9qk6e","action":"edit","statement":"14800d9a811f7383c4a6f2a8c78e17a6e558ab625b07fe2c74316186d803939c","created":{"at":"2026-12-25T22:27:01.391Z","actor":"akc"},"data":{}}

In a terminal, `lorebin list` shows open tasks and incoming suggestions together under Inbox. Records shows closed tasks and current notes, facts and rules. Each heading gives totals by type. Each group shows its 10 newest items by default, and `--limit` applies to each group.

Use `list --inbox` for the whole Inbox in the same order and `list --inbox --status pending` for pending suggestions alone. Use `list --records` to browse Records. The default piped, quiet and JSON views show only open tasks and incoming suggestions. With `--inbox` or `--all`, only an explicit `--limit` limits the number of rows.

## Rationale

Agents can save records without going through the inbox, so the overview must show what was saved recently. Separate groups keep new notes from burying open tasks, which was the reason for the older rule against mixing them.
