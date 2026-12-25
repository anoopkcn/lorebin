# Use read-only SQLite fast path and schema versioning for search index

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T00:19:46.771Z
- TAGS: performance, bug
- FILES: src/index.zig, tests/cli.sh
- ACTION: {"id":"pdanqdpvr8jj","action":"create","statement":"ac83b8ed08660ed76d3e6943567fb70ba7406cdff11a269e93dc282fb2b4eff3","created":{"at":"2026-12-12T00:19:46.771Z"},"data":{}}
- ACTION: {"id":"import-pdanqdpvr8jj","action":"close","statement":"ac83b8ed08660ed76d3e6943567fb70ba7406cdff11a269e93dc282fb2b4eff3","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

- `index.search` unconditionally created `.lorebin/cache`, opened `index.sqlite` read-write, and executed `BEGIN IMMEDIATE` on every query, serializing concurrent readers and failing on read-only checkouts even when the cache was already current.
- `index.sqlite` had no schema version check (`PRAGMA user_version`), so incompatible/legacy schemas failed with `IndexFailed` instead of rebuilding, and recovery deleted only `index.sqlite` without removing companion `-journal`/`-wal`/`-shm` files.
- `errdefer` printed SQLite error diagnostics on recovered corruption and printed `not an error` for internal consistency checks, and CRLF lines kept trailing `\r` in search results.

## Resolution

- Added a read-only fast path (`SQLITE_OPEN_READONLY` + `BEGIN;`) that checks `PRAGMA user_version = 1` and verifies rows match `catalog`; falls back to `BEGIN IMMEDIATE` with `PRAGMA synchronous = NORMAL` only when missing or stale.
- Treated schema mismatches as `CorruptIndex`, removed companion files on rebuild, suppressed spurious recovery stderr messages, and stripped trailing `\r` from returned lines.

## Verification

`zig build && zig build test --summary all` passed (7/7 steps, 4/4 unit tests), covering incompatible schema rebuild and warm read-only search (unit test in `src/index.zig` and read-only cache check in `tests/cli.sh`). Verified seamless rebuild on the repository's existing `.lorebin/cache/index.sqlite`.
