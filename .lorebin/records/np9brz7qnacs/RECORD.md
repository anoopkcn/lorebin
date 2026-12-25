# Explain a Git commit through its message, task and changed lines

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T00:09:43.200Z
- UPDATED: 2026-12-16T00:22:41.743Z
- SLUG: why-commit
- TAGS: v0.8
- FILES: src/why.zig, src/history.zig, src/main.zig
- SOURCE: xg71yhdmd2t6
- FILES: src/diff.zig
- FILES: src/help.zig
- FILES: src/verification.zig
- FILES: tests/changes.sh
- FILES: build.zig
- FILES: README.md
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-16
- ACTION: {"id":"np9brz7qnacs","action":"create","statement":"f234000669a65f11988023fab2aa27a25a36de75c64f695e2f2ae216b133ba2c","created":{"at":"2026-12-16T00:09:43.200Z"},"data":{}}
- ACTION: {"id":"import-np9brz7qnacs","action":"close","statement":"f234000669a65f11988023fab2aa27a25a36de75c64f695e2f2ae216b133ba2c","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Accept short and full commit IDs in lorebin why. Show the message and distinguish direct links to project records from evidence inferred from the changes. Share the review workflow for commits, staged changes and unstaged changes.

## Acceptance criteria

- Preserve the existing source line forms and their behavior without Git.
- Use only local Git history. Cover commits with and without task links, renames, deleted lines, invalid input and a missing repository.
- Keep locations, record citations, bounded output and JSON available in each mode.

## Resolution

Pass a full commit ID, a unique prefix of at least four hexadecimal digits or HEAD to `lorebin why`. The command shows the subject and body. A task ID prefix leads to the local task and directly linked sources. Compare the commit with its first parent, or an empty tree for a root commit. Use the same change review as staged and unstaged comparisons. Text matches suggest related history and cannot establish the author's intent. All records come from the current local index.

## Verification

The short ID ac689b8 found task 8z90c28yemj8 and the tag-filtering finding in c8jpvx35wx5f. Tests confirmed equivalent short and full IDs, HEAD, root and merge commits, an empty commit, a commit without a task link, a shallow boundary, invalid inputs and working edits after the commit. The tests used local temporary repositories.

On arm64 macOS with Zig 0.17.1, Debug and ReleaseSafe passed 39 unit tests and five shell suites. The smoke test and Windows x64 cross-build passed. Windows and Linux execution were not tested.
