# Show the inbox and the latest records in the default list

- TYPE: rule
- CREATED: 2026-12-22T06:13:13.637Z
- UPDATED: 2026-12-29T04:17:55.000Z
- EXTENDS: b8j81jbhndbk
- FILES: src/Overview.zig, src/main.zig
- ACTION: {"id":"8h8wbxvkp0r9","action":"create","statement":"276ec3bf59ff9645c42a7599c5996550764df4738750957b4b651dc2b62c1adc","created":{"at":"2026-12-22T06:13:13.637Z","actor":"akc"},"data":{}}
- ACTION: {"id":"rdrjfyn9qk6e","action":"edit","statement":"14800d9a811f7383c4a6f2a8c78e17a6e558ab625b07fe2c74316186d803939c","created":{"at":"2026-12-25T22:27:01.391Z","actor":"akc"},"data":{}}
- ACTION: {"id":"rg1n1bcpt10e","action":"edit","statement":"88232d83d2cd04be50a91551bca8bc46fd835aeebf7f4b366c28bdaf86fce40e","created":{"at":"2026-12-27T15:37:10.611Z","actor":"akc"},"data":{}}
- FILES: src/interfaces/cli/listing.zig
- FILES: src/interfaces/cli/work.zig
- ACTION: {"id":"6jd63z2cq107","action":"edit","statement":"8ed4bd44475723cc885d915fb0d87b9735738a4bc7f87b33cec20c80c46951c2","created":{"at":"2026-12-27T15:37:10.627Z","actor":"akc"},"data":{}}
- ACTION: {"id":"cvbkxadmtgej","action":"edit","statement":"80e5aceae8a0a8752621e4b4123c46d1f7e3271c29713aa6c66c7e115fc6ab13","created":{"at":"2026-12-29T04:17:55.000Z","actor":"akc"},"data":{}}

`lorebin list` shows open tasks and incoming suggestions together under Inbox. Records shows closed tasks and current notes, facts and rules. Each heading gives totals by type, or says `empty` when the group has none. Each group shows its 10 newest items by default, and `--limit` applies to each group.

Piped text shows the same groups as a terminal, with full IDs and no colors. The default quiet and JSON views show only open tasks and incoming suggestions.

Use `list --inbox` for the whole Inbox in the same order and `list --inbox --status pending` for pending suggestions alone. Use `list --records` to browse Records. With `--inbox` or `--all`, only an explicit `--limit` limits the number of rows.

## Rationale

Agents can save records without going through the inbox, so the overview must show what was saved recently. Separate groups keep new notes from burying open tasks, which was the reason for the older rule against mixing them.

The user approved the piped view on 2026-12-27. Before that, `lorebin list | nvim -` opened a buffer that said only "No matching tasks or suggestions." while the terminal showed saved records. Scripts can use `--quiet` or `--json`, which did not change.
