# Keep the default list focused on open tasks

- TYPE: rule
- CREATED: 2026-12-15T17:30:58.860Z
- UPDATED: 2026-12-15T17:30:58.860Z
- FILES: src/main.zig, src/List.zig
- SOURCE: dfcgsbdvvp56
- ACTION: {"id":"8134qvebzdgr","action":"create","statement":"820b7d7ce368ee31a115e82137210e6a4b3fe2eb3b1668a38b636375e7375d38","created":{"at":"2026-12-15T17:30:58.860Z"},"data":{}}

## Decision

Show all open tasks in `lorebin list`, including blocked tasks. Keep `--ready` for work that can start now. Search continues to cover tasks, notes and decisions.

## Rationale

After one debugging session, nine newer notes appeared ahead of the only open task in one project. Another project listed nine notes even though it had no open tasks. Saving a reusable finding should leave the task list easy to scan.

## Compatibility

Use `list --current` for the previous mix of open tasks, current notes and current decisions. This applies to scripts and JSON consumers too. The default terminal view includes totals so readers can see when the project has notes, decisions or inbox items. Pipes and JSON return only the selected records.
