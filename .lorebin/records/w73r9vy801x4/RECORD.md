# Keep debugging findings searchable and list recently updated records

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T17:03:21.826Z
- FILES: skills/lorebin/SKILL.md, src/Record.zig, src/index.zig
- SOURCE: k35zp617errb
- FILES: src/Project.zig
- FILES: src/ContextQuery.zig
- FILES: src/preview.zig
- FILES: src/main.zig
- FILES: src/metadata.zig
- FILES: src/help.zig
- FILES: tests/cli.sh
- FILES: skills/lorebin/references/records.md
- FILES: skills/lorebin/references/query.md
- FILES: README.md
- FILES: website/docs/index.html
- UPDATED: 2026-12-15T17:18:08.551Z
- VERIFIED: 2026-12-15
- ACTION: {"id":"w73r9vy801x4","action":"create","statement":"42b3373580ae6e2d9f422a0173c351f2f23b73288468a83612e4424dcab94025","created":{"at":"2026-12-15T17:03:21.826Z"},"data":{}}
- ACTION: {"id":"import-w73r9vy801x4","action":"close","statement":"42b3373580ae6e2d9f422a0173c351f2f23b73288468a83612e4424dcab94025","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

Save reusable findings from substantial debugging work and make recent activity visible when an older task changes. Keep the existing creation order for ordinary lists.

## Resolution

The guide asks agents to review reproductions, failed approaches, trade-offs, performance changes and verification gaps before finishing substantial work. Agents update existing tasks, save independent findings in notes linked to the affected files, suggest unresolved work locally and report the IDs.

Use `lorebin list --updated --all` for recent activity. Lorebin maintains a UTC timestamp on changes and leaves unchanged records alone. Old records fall back to their creation time. Direct Markdown edits require the author to supply the update time. Using file modification times instead would make a fresh checkout appear to be a new round of work.

The new field name initially matched text searches for `update`. The index now skips the field name while keeping the original Markdown, timestamps and passage positions.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites passed all 25 unit tests and both shell suites. The smoke test, formatting checks and Git whitespace checks passed.

A separate check rebuilt two project indexes from Markdown. The first run missed two new notes in the top five symptom matches. After revising those titles, the same queries found both. The final set of 17 notes appeared in the first two results for their respective symptoms and in the matching file lists. This tests retrieval after recording. It does not measure how often a new agent will save a finding without a reminder.
