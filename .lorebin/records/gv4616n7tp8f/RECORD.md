# The Zig library owns queue decisions and recoverable record writes for both the CLI and host

- TYPE: fact
- CREATED: 2026-12-24T06:10:21.570Z
- UPDATED: 2026-12-24T06:10:42.100Z
- FILES: src/lorebin.zig, src/Queue.zig, src/storage/Writer.zig, src/engine/Eligibility.zig, src/protocol/Request.zig, tests/library.zig
- ACTION: {"id":"gv4616n7tp8f","action":"create","statement":"28a7e5734ec48ce8eb8d2dd368ac49aee6b05909cb0ed812cffb19778f5e5e90","created":{"at":"2026-12-24T06:10:21.570Z","actor":"akc"},"data":{}}
- ACTION: {"id":"wzz4vhfhwjsr","action":"edit","statement":"e93639219cf223c619ee1531e9f3c0019ba826b662c76fbfe7d1b2b6f7c1c1ef","created":{"at":"2026-12-24T06:10:42.100Z","actor":"akc"},"data":{}}

Both interfaces use the same typed commands and queries. The queue checks live eligibility under the state lock. The writer checks leases and records write intents and retry receipts. Standalone suggestion acceptance keeps its registry reservation across an interruption. Only a create or append needs a write guard. A retry that finds the addition on disk can acknowledge it without writing. Keep the v1 request encoding stable because receipts use its digest.

## Evidence

The library consumer tests retry a claim across sessions and reject a joined mirror as a queue. Both Debug and ReleaseSafe passed 113 Zig tests and 14 CLI suites. The coordination suite passed with the previous client and new host, then with the new client and previous host. In a separate checkout, both binaries returned identical JSON when retrying create, claim, report and finish requests and reading the resulting history.
