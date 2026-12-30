# Keep databases and checkout connections outside Git

- TYPE: rule
- CREATED: 2026-12-30T07:14:19.694Z
- UPDATED: 2026-12-30T07:14:19.694Z
- TAGS: connections
- FILES: src/storage/Checkout.zig, src/storage/Connections.zig, tests/storage.sh
- EXTENDS: tmawp644vfm9+supersedes
- SUBJECT: connections.storage
- DATA: {"connections":"checkout","persistent":"lorebin.sqlite","rebuildable":"index.sqlite"}
- ACTION: {"id":"23xkrepsb52z","action":"create","statement":"46a03e88906d88a6cffc546b55cc2774d05d95d98849857997ffef85c8d3f70b","created":{"at":"2026-12-30T07:14:19.694Z","actor":"akc"},"data":{}}

Use one Lorebin data directory per user. Keep connections and descriptions for each checkout in lorebin.sqlite alongside project registrations, inbox submissions, drafts and coordination history. Use index.sqlite for search indexes and cached rankings. Share the inbox by project ID. A copy, clone or fork starts with no connections. Keep the project ID, optional fork origin, Markdown records and attachments in .lorebin/.

## Rationale

The user chose two databases outside the repository so that agents can share submissions across worktrees and Git only sees project files. A separate index can be rebuilt without losing private or historical data.
