# Removal is refused when it could restore a replaced record

- TYPE: note
- CREATED: 2026-12-26T10:48:29.768Z
- UPDATED: 2026-12-26T10:48:29.768Z
- FILES: src/storage/Writer.zig
- CLAIM: c-1wjxxf1enf4j
- PRODUCER: akc
- RUN: c-1wjxxf1enf4j
- EVENT: 7ebbt8vpttpj
- CHECK: passed
- SOURCE: 2zaqczc6yf7e@ef96ed1b000d8e0e035d318020d115462c7f8793e3b5e9d7c459aed94f03aee2
- ACTION: {"id":"7ebbt8vpttpj","action":"create","statement":"103f834185ed846174d224257175c92fd5b73d59a3a57483cad6d3355301e80d","created":{"at":"2026-12-26T10:48:29.768Z","actor":"akc"},"data":{"producer":"akc","run":"c-1wjxxf1enf4j","event":"7ebbt8vpttpj"}}

remove now stops with exit code 2 if the record replaced another one that still exists. The preview lists the older IDs in replaces. This works for facts, rules and notes, for a joined checkout and on the host. A withdrawn replacement also stays, because Lorebin refuses to unlink it.

The owner can still restore the older record with edit NEW --unlink OLD. That names the link, so it is a deliberate undo. A leftover mark was not needed.

Deleting RECORD.md by hand or reverting it in Git can still bring the older record back. Checked on branch release-0.22-prep before committing: 125 of 125 unit tests, 19 of 19 shell suites, 43 of 43 Node tests and 10 of 10 checks against TMP commit f620776 passed. Linux and Windows were not tested.
