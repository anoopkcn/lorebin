# Bump the Lorebin patch version to 0.1.1

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T04:26:56.566Z
- FILES: build.zig.zon
- ACTION: {"id":"026wdykm3kq6","action":"create","statement":"f9a4c77191a58adfb654c166cc1d2770bba7143671e35331839a2234fa9c38b2","created":{"at":"2026-12-12T04:26:56.566Z"},"data":{}}
- ACTION: {"id":"import-026wdykm3kq6","action":"close","statement":"f9a4c77191a58adfb654c166cc1d2770bba7143671e35331839a2234fa9c38b2","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

The release workflow was added after the local `v0.1.0` tag. Setting `.version` in `build.zig.zon` to `0.1.1` lets the next release use a new tag without moving the old one.

## Verification

`zig build`, `zig build test` and `zig build release` passed. The CLI reported `0.1.1` in text and JSON. After regenerating `SHA256SUMS`, `sh tests/release.sh v0.1.1` verified all four archives and tested the installer on Apple Silicon. The workflow's version check accepted `v0.1.1` and rejected `v0.1.0`.

The local `v0.1.1` tag points to commit `a8a9a6f`, which sets the version to `0.1.1`.
