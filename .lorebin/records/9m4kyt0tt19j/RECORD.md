# Release Lorebin 0.2.0

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T06:04:02.164Z
- FILES: build.zig.zon
- SOURCE: 2f18s1xc2qk2
- VERIFIED: 2026-12-12
- ACTION: {"id":"9m4kyt0tt19j","action":"create","statement":"3599af9423669678b7613afce838b010cfd627ba7cdba2dc94e73250bb468e7f","created":{"at":"2026-12-12T06:04:02.164Z"},"data":{}}
- ACTION: {"id":"import-9m4kyt0tt19j","action":"close","statement":"3599af9423669678b7613afce838b010cfd627ba7cdba2dc94e73250bb468e7f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Version `0.2.0` adds skill management for five coding agents and improves how `context` ranks passages and matches word forms and identifiers. The release workflow publishes the Linux and macOS archives and `SHA256SUMS` when the matching tag is pushed.

## Verification

`zig build` produced a CLI that reported `0.2.0` in text and JSON. Both `zig build test` and `zig build test -Doptimize=ReleaseSafe` passed. The version check in the workflow matched `v0.2.0`.

`zig build release` built all four archives. After generating `SHA256SUMS` in `zig-out/releases`, `sh tests/release.sh v0.2.0` verified the archives and tested the installer on Apple Silicon. The installed guide matched the source, and the installer rejected a corrupt archive.
