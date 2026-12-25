# Build Lorebin and use zig-out/bin/lorebin for project records

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.571Z
- UPDATED: 2026-12-22T01:18:34.571Z
- FILES: build.zig
- SUBJECT: repo.binary
- ACTION: {"id":"naw86g22a59h","action":"create","statement":"f6c4836475d2c1a464c0dfa382074b6e45149ea7638480c8d460c9acf028d252","created":{"at":"2026-12-22T01:18:34.571Z","actor":"akc"},"data":{}}

From the repository root, run `zig build` and use `zig-out/bin/lorebin` to read and write this project's records.

## Rationale

The records should be handled by the version of Lorebin in this checkout. An installed release can lack its current commands, verbs and checks.
