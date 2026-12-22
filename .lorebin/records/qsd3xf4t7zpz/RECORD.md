# Run zig build test to verify changes

- TYPE: rule
- CREATED: 2026-12-22T01:18:34.587Z
- UPDATED: 2026-12-22T01:18:34.587Z
- FILES: build.zig, src, tests
- SUBJECT: repo.verify
- ACTION: {"id":"create","action":"create","revision":"d77162ba77939273413bb93af01f8059c9d9610fc09f49511dd8f7b451d56954","created":{"at":"2026-12-22T01:18:34.587Z","actor":"akc"},"data":{}}

Run `zig build test` from the repository root to verify changes.

## Rationale

It is the repository's standard check and covers the unit tests and the shell tests connected to the build.
