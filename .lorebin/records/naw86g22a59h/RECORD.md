# Build Lorebin and use zig-out/bin/lorebin for project records

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.571Z
- UPDATED: 2026-12-27T14:35:05.713Z
- FILES: build.zig
- SUBJECT: repo.binary
- ACTION: {"id":"naw86g22a59h","action":"create","statement":"f6c4836475d2c1a464c0dfa382074b6e45149ea7638480c8d460c9acf028d252","created":{"at":"2026-12-22T01:18:34.571Z","actor":"akc"},"data":{}}
- ACTION: {"id":"6bhs3y9m7aq0","action":"edit","statement":"cf3def580e208a493c20588766740afc4ce3b8225dadc9fc906a08a1a3e71dd5","created":{"at":"2026-12-27T14:34:50.999Z","actor":"akc"},"data":{}}
- ACTION: {"id":"xqjs64531h6q","action":"edit","statement":"21fb8123a453c957c22817d53397462258bb4d28d51eb07e1644730c5c6cf34f","created":{"at":"2026-12-27T14:35:05.713Z","actor":"akc"},"data":{}}

From the repository root, run `zig build` and use `zig-out/bin/lorebin` to read and write this project's records. After changing the source, rebuild before saving records, even if the change is not committed yet. If `zig-out/bin/lorebin` is also the `lorebin` on your PATH, building switches every project to the new version. Tell the user when that matters. If you think the build should wait, ask before saving records with an older version.

## Rationale

The records should be handled by the version of Lorebin in this checkout. An installed release can lack its current commands, verbs and checks.
