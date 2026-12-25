# lorebin show <ID> should show the record of any id including inbox,outbox other project(this should have p-projecid/id)

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T17:30:08.833Z
- VERIFIED: 2026-12-14
- ACTION: {"id":"k6xk2cqqz6bz","action":"create","statement":"6a574c2bc468b7649060d7fb25ec2514eceaafdd26a3d2d0b7759ba1b8dc9472","created":{"at":"2026-12-14T17:30:08.833Z"},"data":{}}
- ACTION: {"id":"import-k6xk2cqqz6bz","action":"close","statement":"6a574c2bc468b7649060d7fb25ec2514eceaafdd26a3d2d0b7759ba1b8dc9472","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

`lorebin show ID` reads a local record or a suggestion in the current project's inbox or outbox. The default task summary includes verification warnings, blockers and the next step. Use `--full` for the Markdown or the suggestion body. A project ID selects the current, preferred or only available checkout. A qualified reference such as `PROJECT/SLUG` reads a record without exposing the other project's suggestions.

Slugs are optional. Lorebin resolves them to permanent IDs when saving links. An ambiguous short ID or slug requires a full ID. The command guide, examples and tests use the new `list`, `show`, `edit` and `similar` commands. Inbox review history and merging remain separate work.

## Verification

On macOS, `zig build test` and the ReleaseSafe suite passed all 18 unit tests and both shell suites. The smoke test passed, including concurrent edits and attempts to claim the same slug. The CLI suite covers qualified reads, private suggestions, ambiguous references, editor failures and stale revisions. The Windows x64 ReleaseSafe binary cross-compiled. It was not run on Windows.
