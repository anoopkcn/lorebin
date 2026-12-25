# Show when a record's files changed after its last verification

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:36:41.551Z
- TAGS: agents, retrieval
- FILES: src/main.zig, src/verification.zig, src/source.zig, src/help.zig, tests/cli.sh, README.md, website/docs/index.html, skills/lorebin/SKILL.md
- VERIFIED: 2026-12-13
- ACTION: {"id":"s9mgd93vz9et","action":"create","statement":"92c6780e10bde98a6637d0cb6dd34f3cc6a3b4ea43d5bab65c8f1a969c345b0f","created":{"at":"2026-12-12T18:36:41.551Z"},"data":{}}
- ACTION: {"id":"import-s9mgd93vz9et","action":"close","statement":"92c6780e10bde98a6637d0cb6dd34f3cc6a3b4ea43d5bab65c8f1a969c345b0f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Help readers of `lorebin resume ID` decide whether to repeat a check when a path in `FILES` has changed since `VERIFIED`. Lorebin must work in any project directory, with or without Git. It must never run commands found in a record.

## Findings

In Lorebin 0.4.1, `resume` reads the Markdown directly and displays `VERIFIED` in text and as `.result.verified` in JSON. The parser accepts any nonempty value. A date and a list of paths alone cannot establish what those files contained when the check ran.

## Background

In [Lauren Tan's interview](https://www.youtube.com/watch?v=JpZvKcq_OPQ), agents first confirm that a reported bug still happens on the main branch because recorded findings can go stale.

`visibleFiles` in `src/source.zig` uses `git ls-files` for source scans. It returns `GitFailed` if it finds a checkout but cannot run Git. An optional history check in `resume` needs to leave the handoff readable in that case.

## Resolution

`resume` checks the paths in `FILES` from the start of the UTC day after `VERIFIED`. It counts local Git commits and reports the latest commit date per path. Same-day commits and uncommitted changes are outside that count. The check runs once per handoff and leaves `search` unchanged.

When Git history is unavailable, `resume` labels a later modification date as approximate. A file can be copied or touched without changing its contents. This works in a plain directory without storing file hashes. The timestamp check skips missing paths and symlinks.

## Verification

`zig build test --summary all` passed all 13 unit tests and both shell suites on macOS with Zig 0.17.1. The CLI test covers a plain directory, a project nested inside a Git repository, missing Git, a leap-day cutoff, two commits on one path, duplicate paths, unsafe paths and both output formats. At `15bfa64` with these changes, `resume wd7009ta144k` reported 13 commits to `src/main.zig` and an approximate date with Git removed from `PATH`.
