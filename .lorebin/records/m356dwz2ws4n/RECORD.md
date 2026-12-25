# Queue commands and workflow state use the typed v2 protocol

- TYPE: fact
- CREATED: 2026-12-24T07:31:06.511Z
- UPDATED: 2026-12-24T07:31:06.511Z
- FILES: src/Queue.zig, src/engine/Command.zig, src/protocol/Host.zig, src/model/Workflow.zig, src/storage/Writer.zig, src/storage/Registry.zig, src/storage/Project.zig
- QUALIFIES: gv4616n7tp8f+supersedes
- ACTION: {"id":"m356dwz2ws4n","action":"create","statement":"9e664712f0797a5d985112561b21063eee1844777b432ecd56a8ab8019535ded","created":{"at":"2026-12-24T07:31:06.511Z","actor":"akc"},"data":{}}

Local actions go directly to the Zig queue. A shared client sends a snapshot or execute request to /v2/project. Upgrade hosts and clients together. CLI JSON version 2 exposes the active workflow variant under workflow.state. The queue checks eligibility under the state lock. The writer checks leases and persists write intents and receipts. Retry identity covers the typed mutation and ignores only generated record timestamps. Check the original outcome before retrying across the protocol change because old keys conflict. Standalone suggestion acceptance keeps its registry reservation across an interruption. If a retry finds the addition on disk it can acknowledge the write without a new guard. Every checkout needs .lorebin/id and the registry requires schema 9. Only the search cache is rebuilt automatically.

## Evidence

A temporary host rejected the v1 endpoint and flat requests. It replayed a typed claim and rejected reuse of its key with a different lease. A claim made by the previous binary stayed active when retrying its key returned a conflict. An isolated checkout rebuilt its search cache from schema 22 to 23, preserved the record bytes and rejected an older registry without modifying its version.
