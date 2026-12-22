# Build Lorebin and use zig-out/bin/lorebin for project records

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.571Z
- UPDATED: 2026-12-22T01:18:34.571Z
- FILES: build.zig
- SUBJECT: repo.binary
- ACTION: {"id":"create","action":"create","revision":"2b4f8a6de5404450e82693cce96732d62a970e7945a7a2f203a09b294dffa38d","created":{"at":"2026-12-22T01:18:34.571Z","actor":"akc"},"data":{}}

From the repository root, run `zig build` and use `zig-out/bin/lorebin` to read and write this project's records.

## Rationale

The records should be handled by the version of Lorebin in this checkout. An installed release can lack its current commands, verbs and checks.
