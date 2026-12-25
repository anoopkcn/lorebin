# Show the review history of inbox and outbox suggestions

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T21:59:27.694Z
- FILES: src/Suggestion.zig, src/Registry.zig, src/main.zig, src/List.zig, src/help.zig, tests/cli.sh, README.md, skills/lorebin/SKILL.md, website/docs/index.html
- VERIFIED: 2026-12-14
- ACTION: {"id":"vc2qh3gtfpzg","action":"create","statement":"198288493076bb87e4eb55deee5bdb43b9ee1a7d48dc33d64cabec5bbe160cd4","created":{"at":"2026-12-14T21:59:27.694Z"},"data":{}}
- ACTION: {"id":"import-vc2qh3gtfpzg","action":"close","statement":"198288493076bb87e4eb55deee5bdb43b9ee1a7d48dc33d64cabec5bbe160cd4","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Use `show ID --history` to read a suggestion from submission through review and follow-ups to its outcome. Keep private inbox entries out of the outbox. Preserve what is known about older suggestions when upgrading the registry.

## Verification plan

Check the text and JSON views from both projects, concurrent replies, duplicate retries, interrupted acceptance and a registry upgrade. Confirm that rebuilding a checkout's search index leaves the history intact.

## Resolution

Run `show ID --history` with a suggestion ID or slug. The JSON array at `.result.history` numbers the events visible to this project in order. Inbox reviews stay private. Use `review ID --request-changes -m TEXT` to share a request with the sender. A reply from the outbox requires an enabled connection. Both leave the suggestion pending.

Registry version 6 keeps events with the suggestion across worktrees and index rebuilds. It preserves the order of earlier evidence and leaves unknown timestamps empty. Older binaries can report `CorruptIndex` after the upgrade, so update all copies that share the registry. Merging evidence into an existing record remains separate work.

## Verification

On macOS, the Debug and ReleaseSafe suites each passed all 18 unit tests and both shell suites. The smoke test, Zig formatting and Git whitespace checks passed. The Windows x64 ReleaseSafe binary cross-compiled. I did not run it on Windows.

The registry test checks the privacy and order of existing reviews across an upgrade and an interrupted acceptance. All 64 text and JSON comparisons with the build before simplification matched. They cover both projects after submission, a request with a private review, a reply and acceptance.
