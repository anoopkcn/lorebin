# List all records and closed tasks with ls

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T03:02:15.358Z
- FILES: src/main.zig, src/Catalog.zig, src/Record.zig, tests/cli.sh, README.md
- ACTION: {"id":"tdsmvqc8wmx3","action":"create","statement":"f5fa1a7aa6ef8b74923da68237f3bc4ef4816ce1b8898b449f9f0c92facbf0e9","created":{"at":"2026-12-12T03:02:15.358Z"},"data":{}}
- ACTION: {"id":"import-tdsmvqc8wmx3","action":"close","statement":"f5fa1a7aa6ef8b74923da68237f3bc4ef4816ce1b8898b449f9f0c92facbf0e9","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

Listing closed work required a search term. In the shared listing code, `ready` built and deduplicated a list of unresolved dependencies just to check whether it was empty.

## Resolution

Use `ls -c` or `ls --closed` for closed tasks and `ls -a` or `ls --all` for every record. The all-record listing shows the task status or record type. Plain `ls` still includes blocked open tasks. The `ready` command skips a task at the first missing, open or non-task dependency. The `resume` command still reports every unresolved dependency.

## Verification

The new CLI test failed on the original binary at `ls -c`. With Zig 0.17.1, `zig build test --summary all` passed all seven steps, including checks for mixed record types, JSON and conflicting filters.

In a temporary project, I gave a note `STATUS: CLOSED` and made an open task depend on it. I gave another task a closed dependency followed by a missing one. Both tasks appeared in `ls` and neither appeared in `ready`. Only the closed task appeared in `ls --closed`, and `ls -a` labeled the note `NOTE`.
