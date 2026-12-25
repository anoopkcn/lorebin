# Find similar records across worktrees and projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T20:57:23.423Z
- FILES: src/index.zig, src/main.zig, src/Registry.zig, src/similar.zig, tests/cli.sh
- FILES: src/help.zig
- FILES: README.md
- FILES: skills/lorebin/SKILL.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-14
- ACTION: {"id":"941zdc1kdvaz","action":"create","statement":"e837e21a32fc5dad004b9ba80fdd8b846348a0b67e1682206df642388f019bb5","created":{"at":"2026-12-14T20:57:23.423Z"},"data":{}}
- ACTION: {"id":"import-941zdc1kdvaz","action":"close","statement":"e837e21a32fc5dad004b9ba80fdd8b846348a0b67e1682206df642388f019bb5","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Find related records from registered worktrees and other projects with `similar` and `show ID --similar`. A suggestion accepted in one checkout should still be discoverable from another. Keep other projects' inboxes private.

## Verification plan

Compare the same report in two worktrees before and after acceptance. Change the title and close the task in just one checkout, then search for the old title with a limit of one.

## Resolution

`similar` and `show ID --similar` check registered worktrees, the current project's inbox and enabled direct connections. With `project scope local`, they omit connections. Use `--local` for one checkout and the shared inbox. A qualified external record still defaults to the selected external checkout. Ordinary `search` keeps its existing scope.

Each project and record ID counts once toward the limit. The strongest match determines rank. For each returned record, the lookup checks the other worktree indexes for revisions whose titles or files no longer match. Inspect `.result[].revisions` before relying on a task status and `.skipped` if `.incomplete` is true. External citations on inbox submissions and merging suggestions remain separate work.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites each passed all 18 unit tests and both shell suites. The smoke test passed. The linked worktree test found the accepted task from the other checkout and kept both revisions visible when only one matched. Tests also covered scope overrides, interrupted acceptance, branch changes, inherited IDs in a fork, private inboxes, a missing worktree and ambiguous or unavailable external checkouts. The Windows x64 ReleaseSafe binary cross-compiled. It was not run on Windows.
