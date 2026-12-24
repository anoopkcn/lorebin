# The Zig library owns queue decisions and recoverable record writes for both the CLI and host

- TYPE: fact
- CREATED: 2026-12-24T06:10:21.570Z
- UPDATED: 2026-12-24T06:10:42.100Z
- FILES: src/lorebin.zig, src/Queue.zig, src/storage/Writer.zig, src/engine/Eligibility.zig, src/protocol/Request.zig, tests/library.zig
- ACTION: {"id":"create","action":"create","revision":"e32db20291dc9986c457985e3d05d7e74bfa5b1ca9a9fcfd828552c6d8cc6c64","created":{"at":"2026-12-24T06:10:21.570Z","actor":"akc"},"data":{}}
- ACTION: {"id":"wzz4vhfhwjsr","action":"edit","revision":"131d32782db38a680a16b6c6482ce5deacb5d8c1fe9b19699083d454612e0d09","created":{"at":"2026-12-24T06:10:42.100Z","actor":"akc"},"data":{}}

Both interfaces use the same typed commands and queries. The queue checks live eligibility under the state lock. The writer checks leases and records write intents and retry receipts. Standalone suggestion acceptance keeps its registry reservation across an interruption. Only a create or append needs a write guard. A retry that finds the addition on disk can acknowledge it without writing. Keep the v1 request encoding stable because receipts use its digest.

## Evidence

The library consumer tests retry a claim across sessions and reject a joined mirror as a queue. Both Debug and ReleaseSafe passed 113 Zig tests and 14 CLI suites. The coordination suite passed with the previous client and new host, then with the new client and previous host. In a separate checkout, both binaries returned identical JSON when retrying create, claim, report and finish requests and reading the resulting history.
