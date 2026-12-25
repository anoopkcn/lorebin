# Derive project slugs from registered directory names

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T21:41:28.513Z
- FILES: src/Registry.zig, src/main.zig, src/Project.zig, tests/cli.sh
- SOURCE: e2z4c29cg2bb
- FILES: src/help.zig
- FILES: README.md
- FILES: website/docs/index.html
- FILES: website/index.html
- FILES: skills/lorebin/SKILL.md
- VERIFIED: 2026-12-14
- ACTION: {"id":"erd2gpw46azj","action":"create","statement":"b0b90cd8c1caac4317cda8f638b2ac407e0c87e98e0fbbca79201ad6b78b320f","created":{"at":"2026-12-14T21:41:28.513Z"},"data":{}}
- ACTION: {"id":"import-erd2gpw46azj","action":"close","statement":"b0b90cd8c1caac4317cda8f638b2ac407e0c87e98e0fbbca79201ad6b78b320f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let people address projects by directory name in commands such as `show zenv/install` and `new TITLE --inbox --source zenv/install`. Keep full project IDs in saved references and connections. Preserve the existing rules for selecting a checkout and report ambiguous names.

## Resolution

Run `project list` to see the local slugs. Lorebin derives each slug from the registered directory name. For different projects named `zenv`, it tries the parent and directory together, for example `develop-zenv`. If that also collides, use the full ID. Unavailable paths still count, so a temporary outage cannot silently give a name to another project.

Project slugs select the project ID before checkout selection. Worktrees keep the existing checkout preference rules. A bare name in `show` checks local records and suggestions first. Qualified references, searches, connections and outbox destinations accept project slugs. Saved links, suggestions and connections keep full IDs across renames. The registry needs no migration.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites each passed all 18 unit tests and both shell suites. The smoke test, Zig formatting and Git whitespace checks passed. The Windows x64 ReleaseSafe build cross-compiled. I did not run it on Windows.

The CLI tests cover normalized names, collisions with record names, duplicate project names, identical parent names, unavailable paths, reserved IDs, multiple checkouts, renames, external citations and outbox permissions. After the ID migration, I checked `show zenv` and `show lorebin/erd2` against existing registrations.
