# Add -r/--reverse flag to ls

- TYPE: work
- CREATED: 2026-12-12T03:51:17.116Z
- STATUS: CLOSED
- FILES: src/main.zig, tests/cli.sh, README.md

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

