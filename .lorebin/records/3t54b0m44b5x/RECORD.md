# Filter ls by record type

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T03:05:44.191Z
- FILES: src/main.zig, tests/cli.sh, README.md
- SOURCE: tdsmvqc8wmx3
- ACTION: {"id":"3t54b0m44b5x","action":"create","statement":"a2102645c67154155843f3a7a44273c8613ce002c0dacabf815683d3e82985a4","created":{"at":"2026-12-12T03:05:44.191Z"},"data":{}}
- ACTION: {"id":"import-3t54b0m44b5x","action":"close","statement":"a2102645c67154155843f3a7a44273c8613ce002c0dacabf815683d3e82985a4","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

At `51d7103`, `ls -a` listed all record types together. The command `lorebin --root tests/zenv ls --type note` failed with exit code 2.

## Resolution

The `ls` and `new` commands share the parser for `--type`. A note or decision filter works on its own. The task filter selects open tasks by default, closed tasks with `-c` and both with `-a`. Only task listings accept `-c`.

## Verification

With Zig 0.17.1, `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed all seven steps. The CLI tests cover notes, decisions including superseded choices, both task statuses and conflicting filters.

In a temporary project with two open tasks, one closed task, a note and a decision, I compared each `ls --type TYPE -a --json` result with the matching subset of `ls --all --json`. All three matched. I checked that `ready` omitted the blocked task and that missing or invalid types and conflicting flags returned exit code 2 with empty standard output.
