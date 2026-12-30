# Rebuilding the search index preserves drafts and saved revisions

- TYPE: fact
- CREATED: 2026-12-30T07:14:19.736Z
- UPDATED: 2026-12-30T07:14:19.736Z
- FILES: tests/storage.sh, src/storage/State.zig, src/search/snapshot.zig
- INFORMS: 23xkrepsb52z
- QUALIFIES: 04dh4v37wf10+supersedes
- ACTION: {"id":"pnymk82fhazw","action":"create","statement":"09f21b5e910ef01f1d5c17f2f8209dd695a11f221949147fbc30dbcd47e154fb","created":{"at":"2026-12-30T07:14:19.736Z","actor":"akc"},"data":{}}

In standalone projects, lorebin.sqlite holds the queue and revisions for each checkout. The project inbox is shared across worktrees. A linked worktree saves a new record or edit as a private draft by default. Removing the worktree lets the primary checkout recover unsent drafts and keep submitted suggestions. Only index.sqlite is disposable.

## Evidence

tests/storage.sh creates two linked worktrees, submits a new record and edits, checks for stale edits, removes the worktrees, deletes index.sqlite and verifies the recovered drafts and history after sync. The test passed in zig build test.
