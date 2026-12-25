# Fix project resolution, missing records dir, resume I/O and CLI args

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T00:24:31.510Z
- TAGS: bug, performance
- FILES: src/Project.zig, src/Catalog.zig, src/Record.zig, src/main.zig, tests/cli.sh
- ACTION: {"id":"s6g39sh82hck","action":"create","statement":"40efc0cdadd544c32ba3c6ac1747a24d3fa9a2a0e9e3f8ac7750363216021bbf","created":{"at":"2026-12-12T00:24:31.510Z"},"data":{}}
- ACTION: {"id":"import-s6g39sh82hck","action":"close","statement":"40efc0cdadd544c32ba3c6ac1747a24d3fa9a2a0e9e3f8ac7750363216021bbf","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

- `Project.open` failed with `FileNotFound` when `.lorebin/` existed without `records/` (e.g. a fresh Git clone after `lorebin init` before creating the first record).
- `Project.resolve` skipped existence checks for full 19-char IDs, allowing `new --depends-on` to create dangling links and causing `show`/`update` on symlinks to exit `1` (`NotDir`/`SymLinkLoop`) instead of `3`. Empty ID directories could also trigger false `Ambiguous` suffix matches.
- `Project.update` did not preserve existing `RECORD.md` permissions, and `Catalog.load` did not pre-size its map or skip `NotDir`/`IsDir`.
- `resume` called `Catalog.load` (reading and hashing every record) just to check its own `DEPENDS-ON` targets, failing if an unrelated record was malformed.
- `Args` stripped `--json` before `--root` (so `--root --json ls` printed JSON usage with exit `0`), lacked `--` end-of-options handling, read all of `stdin` in `append` before validating arguments/ID, and reported generic invalid arguments when closing a non-task.

## Resolution

- Made `Project.records` optional on read and created `.lorebin/records` lazily in `createRecord`.
- Checked target existence via `hasRecord` in `Project.resolve` for both full IDs and suffix matches, preserved file permissions in `Project.update`, inlined single-use `readFrom`, and pre-sized/hardened `Catalog.load`.
- Changed `resume` to read only the target record and its direct `DEPENDS-ON` targets.
- Added `--` delimiter support to `Args`, parsed `--root` before `--json`, validated `append` options and ID before reading `stdin`, and emitted a clear error when closing a non-task.

## Verification

`zig build && zig build test --summary all` passed (7/7 steps, 5/5 unit tests), covering `.lorebin/` without `records/`, `--` flag arguments, `--root --json ls`, closing a note, nonexistent full IDs on `new --depends-on`, symlinked `show` exit 3, and `resume` succeeding alongside an unrelated conflicted record.
