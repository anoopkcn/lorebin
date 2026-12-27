# Write a release note for every release

- TYPE: rule
- CREATED: 2026-12-27T15:51:19.671Z
- UPDATED: 2026-12-27T15:52:21.579Z
- TAGS: release
- FILES: .github/workflows/release.yml, CONTRIBUTING.md
- SUBJECT: release.notes
- ACTION: {"id":"2r5tv9txa2zm","action":"create","statement":"d9e01523c69754e1dfcad5b2f1352eeadcd3825f3f4bfb4471616c2b00cb1a05","created":{"at":"2026-12-27T15:51:19.671Z","actor":"akc"},"data":{}}
- SLUG: release-note
- ACTION: {"id":"kermhnd1k43q","action":"metadata","statement":"d9e01523c69754e1dfcad5b2f1352eeadcd3825f3f4bfb4471616c2b00cb1a05","created":{"at":"2026-12-27T15:52:21.579Z","actor":"akc"},"data":{}}

Write the note in releases/vVERSION.md and commit it before creating the tag. This applies to patch releases too. Cover every change since the last published release, including versions that were set but never tagged. Say what changed for users first, then what to update in scripts, shared projects and code that uses the Zig library.

Do not create or push a release tag without the note. If a release went out without one, add the file and update the notes on GitHub.

## Rationale

The user decided this on 2026-12-27, after v0.22.2 was tagged without a note. The release workflow reads the note from the tagged commit. If the file is missing, GitHub lists the changes by itself and does not say what a user has to do differently.
