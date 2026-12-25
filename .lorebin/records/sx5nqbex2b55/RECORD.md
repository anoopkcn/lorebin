# Simplify Project, main and source checks and speed up source scans

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T02:44:48.012Z
- TAGS: performance
- FILES: src/Project.zig, src/main.zig, src/source.zig
- ACTION: {"id":"sx5nqbex2b55","action":"create","statement":"f2026de61b13c0a22aa5304f56cac4801b37315b125479be04b787f4d979e365","created":{"at":"2026-12-12T02:44:48.012Z"},"data":{}}
- ACTION: {"id":"import-sx5nqbex2b55","action":"close","statement":"f2026de61b13c0a22aa5304f56cac4801b37315b125479be04b787f4d979e365","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

- `Project.hasRecord` opened `RECORD.md`, called `file.stat`, and closed the handle when `dir.statFile(..., .{ .follow_symlinks = false })` checks regular-file existence without opening the file.
- `Project.statListed` and `Project.readListed` re-checked `p.records == null` and propagated `error.NoSpaceLeft` from `bufPrint` even though both only receive 19-byte IDs listed from an open `p.records` directory.
- `Project.resolve` accepted arbitrarily long suffix strings and scanned `.lorebin/records/` even when the suffix exceeded 10 characters.
- `main.zig` duplicated error reporting between `error.WriteFailed` and `else`.
- `source.visibleFiles` copied every path returned by `git ls-files` even though `result.stdout` already lives in the command arena.
- `source.scan` re-checked `catalog.records.contains(request.ref)` after `Project.resolve` had already verified it, used positional `file.reader` instead of `file.readerStreaming`, and ran full-file NUL and UTF-8 validation before checking whether the file even contained the target ID or `TODO`.
- `source.todoMarker` scanned for `TASK(`, extracted the file extension, and compared 19 extensions on every line of a matching file before checking whether the line contained `TODO`.

## Resolution (2026-12-12)

- Switched `Project.hasRecord` to `dir.statFile`, removed redundant `p.records` checks and `NoSpaceLeft` propagation in `statListed`/`readListed`, and bounded `valid_suffix` to at most 10 characters in `Project.resolve`.
- Folded `error.WriteFailed` into the `else` branch in `src/main.zig`.
- Reused `result.stdout` directly in `source.visibleFiles`, dropped the redundant `catalog.records.contains` check in `source.scan`, switched source reads to `readerStreaming`, checked for the target needle before full-file NUL/UTF-8 validation, and checked for `TODO` first in `todoMarker`.

## Verification (2026-12-12)

- `zig build && zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` pass all 7/7 steps and 7/7 unit tests.
- Diff reduces source code by 10 net lines (`+14/-24`).
