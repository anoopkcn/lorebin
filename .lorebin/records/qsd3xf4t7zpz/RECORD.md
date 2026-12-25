# Run zig build test to verify changes

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.587Z
- UPDATED: 2026-12-22T01:18:34.587Z
- FILES: build.zig, src, tests
- SUBJECT: repo.verify
- ACTION: {"id":"qsd3xf4t7zpz","action":"create","statement":"3b4a22d05771de58c40ea6536c29e22a546aa38ce6e49254047091670f205608","created":{"at":"2026-12-22T01:18:34.587Z","actor":"akc"},"data":{}}

Run `zig build test` from the repository root to verify changes.

## Rationale

It is the repository's standard check and covers the unit tests and the shell tests connected to the build.
