# Lorebin opens the task tree and follows memory links with tree ID

- TYPE: note
- CREATED: 2027-01-02T10:17:00.031Z
- UPDATED: 2027-01-02T10:17:00.031Z
- FILES: src/interfaces/cli/application.zig, src/interfaces/cli/browse.zig, src/interfaces/cli/help.zig, tests/relations.sh
- REVISITS: kk0dqmcc05y9
- COMMAND: zig build test --summary all
- ACTION: {"id":"6pzvmdmz2my0","action":"create","statement":"1f588f8b1837008f4c83e551f329de8d715bc5bcbc6061d2464c06f5cf03e98c","created":{"at":"2027-01-02T10:17:00.031Z","actor":"akc"},"data":{"command":"zig build test --summary all"}}

With no command, Lorebin produced the same text, JSON and quiet output as tree. Explicit list and ls still showed the inbox and recent records. Use tree ID for both directions or add --follow reasons or --follow effects. To inspect direct links, use tree ID --relation VERB --depth 1. The first match is the starting memory at depth zero. The depth option on recall --connected still counts project connections.

All 35 build and test steps and 46 offline benchmark tests passed. The trace benchmark returned the same record IDs in the same order in 432 comparisons with a build that used show for traversal. The separate lorebin.nvim plugin still offers the old tracing flags in lua/lorebin/arguments.lua and uses them in tests/integration.lua.
