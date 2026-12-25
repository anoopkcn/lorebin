# Detect competing decisions without extra keys

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T23:48:27.895Z
- UPDATED: 2026-12-15T23:57:18.454Z
- TAGS: v0.8
- FILES: src/Replacements.zig, src/Catalog.zig
- SOURCE: bkj4qte4kz3q
- FILES: src/Record.zig
- FILES: src/index.zig
- FILES: src/List.zig
- FILES: src/main.zig
- FILES: src/retrieval.zig
- FILES: src/why.zig
- FILES: src/help.zig
- FILES: tests/decisions.sh
- FILES: tests/smoke.sh
- FILES: build.zig
- FILES: README.md
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- FILES: skills/lorebin/SKILL.md
- FILES: skills/lorebin/references/records.md
- VERIFIED: 2026-12-15
- ACTION: {"id":"zy3zm116ezvp","action":"create","statement":"d967c770d069994d4bdcde6dba7fb7bf1482d303bf27cdd118f28478c4d724a2","created":{"at":"2026-12-15T23:48:27.895Z"},"data":{}}
- ACTION: {"id":"import-zy3zm116ezvp","action":"close","statement":"d967c770d069994d4bdcde6dba7fb7bf1482d303bf27cdd118f28478c4d724a2","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let people record approved decisions without inventing keys and scopes. Use existing replacement links to flag competing current decisions and ask agents to review the meaning of related choices.

## Acceptance criteria

- Keep the 12-character IDs for all records. Read each record type from its Markdown header so changing the type never makes the ID misleading.
- Use the existing SQL schema. Keep decision history readable and flag competing replacements until an explicit resolution replaces them.
- Cover the CLI, search, agent guidance and compatibility with earlier checkouts.

## Resolution

Use the Markdown `TYPE` property to distinguish tasks, notes and decisions. All three keep plain 12-character IDs, so correcting the type preserves the ID and incoming references. Projects and suggestions retain their existing prefixes.

Decisions need no extra key or scope. The index stays at version 12. Two current decisions compete if they replace the same earlier decision, directly or through a chain of replacements. Both remain visible. Run `lorebin doctor` to check the files, then `lorebin sync` after external changes. A summary can identify a competing record even when a query returns a single match. Once a maintainer approves the resolution, use one `--supersedes ID` per decision it replaces.

The check cannot detect contradictory wording in unrelated decisions. The agent guide asks agents to compare current rules and the conditions they cover, report contradictions with the relevant IDs and wait for approval before replacing decisions.

## Verification

Debug and ReleaseSafe each passed 39 unit tests and four shell suites on arm64 macOS. The smoke test, format check and project diagnostics passed. The Windows x64 build compiled. Windows and Linux execution were not tested.

The decision tests changed a decision to a note in Markdown, synced it and confirmed that its ID and an incoming source link survived. The tests also covered competing replacements, an unapproved branch, a later revision, an explicit resolution and a result limited to one match. All 111 records in this checkout have 12-character IDs.
