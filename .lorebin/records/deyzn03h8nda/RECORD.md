# Bundle SQLite with FTS5 in the Lorebin executable

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T03:11:57.624Z
- FILES: build.zig, build.zig.zon, src/sqlite.h, .gitignore, src/Catalog.zig, README.md
- SOURCE: 1rhmdmgmzqqn

## Resolution

The CLI and tests compile SQLite 3.55.0 from the release pinned in `build.zig.zon`. The build translates the matching `sqlite3.h` directly, enables FTS5 and omits dynamic extension loading. The executable no longer depends on a system SQLite library. Future SQLite updates require a new pin and a rebuild.

## Verification

The archive matched the [SQLite download page](https://sqlite.org/download.html) SHA3-256 digest `21ba795069fe2197759d1622c281c299e1953c6640c327bc5604e2b0a8367a27`. On this Mac, standalone `zig fetch` cached an extra directory level and a subsequent build reported a hash mismatch. Starting with an empty cache, `zig build --fetch` produced the pinned hash. I built offline in a fresh directory with the prefetched `zig-pkg/` and an empty global cache.

Both `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed. On macOS, `otool -L` listed only `libSystem`. I cross-compiled ReleaseSafe with `-Dtarget=x86_64-linux-musl` and `-Dtarget=aarch64-linux-musl`. The `file` command reported static linkage for both Linux binaries. I did not run them.

In a copy of `tests/zenv`, the new binary returned identical `search torch --json` output without changing the existing index checksum. After the new binary indexed an appended term, both builds found it and `PRAGMA integrity_check` returned `ok`.
