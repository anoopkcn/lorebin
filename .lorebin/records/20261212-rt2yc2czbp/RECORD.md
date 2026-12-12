# Show when a record's files changed after its last verification

- TYPE: task
- STATUS: OPEN
- TAGS: agents, retrieval
- FILES: src/main.zig, src/source.zig

## Objective

Warn the reader of `resume`, and possibly `context`, when the files listed in a record's `FILES` have changed since its `VERIFIED` date. An agent then knows to repeat the check before relying on an old result. In Lauren Tan's interview ([video](https://www.youtube.com/watch?v=JpZvKcq_OPQ)), agents first confirm that a reported bug still happens on main, because recorded context goes stale. Lorebin should report the change and leave the check to the reader, which keeps the rule that it never runs commands found in records.

## Proposed behavior

- `resume` adds a line such as `Changed since verification: src/envbuild.zig (4 commits, latest 2026-11-20)` and a matching field in `--json`.
- Without a `VERIFIED` date, a `FILES` property or Git, the output stays as it is today.
- `src/source.zig` already runs `git ls-files` and falls back to a directory walk when the project is not a Git checkout, so an optional Git call has precedent.

## Open questions

- `VERIFIED` is a date, so commits made later on the same day are ambiguous. Decide whether to compare from the start or the end of that day.
- Decide whether uncommitted changes to the listed files count as changes.
- One Git call per result could make `context` slow. Measure it before adding the line to `context`, or limit it to `resume`.

## Acceptance criteria

- `resume` reports changed files and commit counts for a record whose files changed after `VERIFIED`, and nothing for one whose files did not.
- `resume` still works offline, outside a Git checkout and when `git` is not on `PATH`.

## Verification

Run `zig build test` with a fixture that creates a Git repository, commits a file, records a `VERIFIED` date and then commits a later change. Repeat with `git` removed from `PATH`.

## Next step

Read how `resume` builds its output in `src/main.zig` and how `src/source.zig` calls Git, then decide on the same-day rule.
