# Queue commands use claim IDs and the typed v3 protocol

- TYPE: fact
- CREATED: 2026-12-24T07:31:06.511Z
- UPDATED: 2026-12-25T22:27:01.448Z
- FILES: src/Queue.zig, src/engine/Command.zig, src/protocol/Host.zig, src/model/Workflow.zig, src/storage/Writer.zig, src/storage/State.zig, src/storage/Registry.zig, src/storage/Project.zig
- QUALIFIES: gv4616n7tp8f+supersedes
- ACTION: {"id":"m356dwz2ws4n","action":"create","statement":"9e664712f0797a5d985112561b21063eee1844777b432ecd56a8ab8019535ded","created":{"at":"2026-12-24T07:31:06.511Z","actor":"akc"},"data":{}}
- ACTION: {"id":"bmy047057enb","action":"edit","statement":"a77b520046875886aa6faa9f0d74f1b96c44493b9d8a4cda56b3ed4af054be32","created":{"at":"2026-12-25T22:27:01.448Z","actor":"akc"},"data":{}}

Local actions go directly to the Zig queue. A shared client sends a snapshot or execute request to `/v3/project`. Upgrade hosts and clients together. CLI JSON version 3 exposes the active workflow variant under `workflow.state`. Read the claim ID from `.result.claim.id` after `claim` or from `.claims` in `list --mine --json`. New claim IDs start with `c-`. Suggestion IDs start with `s-` and draft IDs start with `d-`.

The first writable open migrates v2 queue state and receipts. Existing `a-` claims keep their IDs. Use the upgraded binary for all writers.

The queue checks eligibility under the state lock. The writer checks leases and persists write intents and receipts. Retry identity covers the typed mutation and ignores only generated record timestamps. Check the outcome of pending v1 writes before retrying because v1 keys can conflict. Standalone suggestion acceptance keeps its registry reservation across an interruption. If a retry finds the addition on disk it can acknowledge the write without a new guard. Every checkout needs .lorebin/id and the registry requires schema 9. Only the search cache is rebuilt automatically.

## Evidence

In a temporary v2 project, the v3 CLI read claim history without changing the database, replayed claim and report requests with their original IDs and finished the existing claim. After migration, a v2 writable open failed with `IndexFailed` and the v3 CLI could still list the active claims.

During the v2 upgrade, a temporary host rejected the v1 endpoint and flat requests. It replayed a typed claim and rejected reuse of its key with a different lease. A claim made by the v1 binary stayed active when retrying its key returned a conflict. An isolated checkout rebuilt its search cache from schema 22 to 23, preserved the record bytes and rejected an older registry without modifying its version.
