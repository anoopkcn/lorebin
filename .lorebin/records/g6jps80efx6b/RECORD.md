# Add -r/--reverse flag to ls

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T03:51:17.116Z
- FILES: src/main.zig, tests/cli.sh, README.md
- ACTION: {"id":"g6jps80efx6b","action":"create","statement":"f6f02a0ca67964aa051da8b637e887fa8beb7a72ce6d51e29ec3e770ddad0ba5","created":{"at":"2026-12-12T03:51:17.116Z"},"data":{}}
- ACTION: {"id":"import-g6jps80efx6b","action":"close","statement":"f6f02a0ca67964aa051da8b637e887fa8beb7a72ce6d51e29ec3e770ddad0ba5","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

`lorebin ls` always iterated `catalog.records.values()` in ascending ID order (oldest first). Because IDs encode UTC date and creation time, reversing the iteration order shows the most recent records first without re-sorting.

## Resolution (2026-12-12)

- Added `-r` / `--reverse` to `ls` in `src/main.zig`, iterating `catalog.records.values()` from the end when set so both text and `--json` outputs list the most recent records first.
- Combined cleanly with `-a`/`--all`, `-c`/`--closed`, and `--type`; `ready` continues to reject `-r`.
- Updated `usage` in `src/main.zig`, documented `-r`/`--reverse` in `README.md`, and added CLI tests in `tests/cli.sh` covering `ls -a -r`, `ls --type decision --reverse --json`, and `ready -r`.

## Verification (2026-12-12)

- `zig fmt --check src/` passed.
- `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed (7/7 steps, 7/7 unit tests).
- Verified `zig-out/bin/lorebin ls -a -r` and `zig-out/bin/lorebin help` on this repository.

