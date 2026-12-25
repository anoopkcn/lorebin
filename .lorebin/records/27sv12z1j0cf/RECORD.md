# Accept duplicate suggestions into an existing local task or note

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T22:30:34.411Z
- FILES: src/Suggestion.zig, src/Registry.zig, src/main.zig, tests/cli.sh
- FILES: src/Project.zig
- FILES: src/similar.zig
- FILES: src/help.zig
- FILES: README.md
- FILES: skills/lorebin/SKILL.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-14
- ACTION: {"id":"27sv12z1j0cf","action":"create","statement":"1f92760792a64da86c9c2073fc4867bc0e2cb2e674e7aed788219d78aa7b255f","created":{"at":"2026-12-14T22:30:34.411Z"},"data":{}}
- ACTION: {"id":"import-27sv12z1j0cf","action":"close","statement":"1f92760792a64da86c9c2073fc4867bc0e2cb2e674e7aed788219d78aa7b255f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let a reviewer add evidence from another suggestion to an existing task or note in the selected checkout. Keep the original text, status and suggestion histories. Reject a changed target before writing and recover an interrupted acceptance without duplicating evidence.

## Verification plan

Check different branches and worktrees, a task closed after review, decisions, private notes and concurrent retries. Interrupt the registry update after writing and confirm a retry leaves later edits intact.

## Resolution

Refresh matches with `show ID --similar`. For a duplicate, use `accept ID --into RECORD --preview` in the receiving checkout. Review the quoted submission and sender replies, then use the preview revision with `accept ID --into RECORD --revision HASH`. The target keeps its text and status. Private reviews stay with the suggestion. Each duplicate can point to the same record and keep its own history.

Identical record text can appear in different checkouts and branches. The preview revision covers the target ID, project, checkout, Git state when available, record content and proposed addition. Lorebin checks it before committing the reservation. Retry interrupted acceptance with `accept ID` in the original checkout and branch. The suggestion heading identifies an addition that was already written.

## Verification

On macOS, the Debug and ReleaseSafe suites passed all 19 unit tests and both shell suites. The smoke test, formatting and whitespace checks passed. The Windows x64 binary cross-compiled. I did not run it on Windows.

The CLI tests covered a branch switch, closing a task during review, a late reply, decision targets and concurrent retries. A registry trigger interrupted acceptance after the write. Retrying preserved a later edit and recorded one outcome. In two clones at the same commit, the other checkout rejected the preview. Eight concurrent attempts in the reviewed checkout appended one copy. A second suggestion joined the same record and kept its own history.
