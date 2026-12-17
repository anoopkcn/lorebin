# Simplify Catalog, Project, index helpers and redundant CLI test

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T03:42:38.112Z
- FILES: src/Catalog.zig, src/Project.zig, src/index.zig, tests/cli.sh

## Findings

- `Project.statListed` was only called by `Catalog.checkFile`, which was only called in production by `Loader.check`. `Catalog.loadAt` was a test-only wrapper in module scope.
- `index.indexPath` returned `!?[:0]const u8` solely so `create == false` could map `error.FileNotFound` to `null`, even though its only `create == false` caller (`cached`) already converts all errors to `null` and both `create == true` callers unwrapped `.?`.
- `index.sync` branched on `read_only` to prepare two `SELECT` statements over `stamps`, even though `stamp` lives in the same compact B-tree row and column 3 is only read when `!read_only`.
- `tests/cli.sh` had a redundant `ls --type decision --json` check whose filtering, JSON formatting, `Kind` enum parsing, and decision ID order were already covered by `ls --type note`, `ls -a --type task --json`, and `ls -a` labels.

## Resolution (2026-12-12)

- Folded `Catalog.checkFile` into `Project.statListed` (returning `!?Io.File.Stat`), removed `Catalog.loadAt`, and called `project.statListed` twice directly in the `Catalog.zig` unit test.
- Changed `index.indexPath` to return `![:0]const u8` and dropped `orelse return null` in `cached` and `.?` in `store` and `search`.
- Unified `index.sync` to prepare `"SELECT doc, id, revision, stamp FROM stamps"`.
- Removed the redundant `ls --type decision --json` check from `tests/cli.sh`.

## Verification (2026-12-12)

- `zig fmt --check src/` passed.
- `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed (7/7 steps, 7/7 unit tests).
- Interleaved ReleaseSafe benchmark (`.lorebin/records/xq3ywxafmprm/hpc_bench.py`) against the pre-change baseline (`2eb3583`, medians in ms, identical `ls --json` and `search --json`):
  - 100 records: `ls` 3.0 -> 3.1, `search` 3.1 -> 3.1, `ls after one edit` 2.8 -> 2.8
  - 1000 records: `ls` 4.1 -> 4.1, `search` 4.2 -> 4.2, `ls after one edit` 4.6 -> 4.7
  - 10000 records: `ls` 18.4 -> 18.4, `search` 19.9 -> 19.9, `ls after one edit` 21.2 -> 21.1
- Net code diff: `+24/-42` (−18 lines).

