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

In a copy of `tests/zenv`, the new binary returned identical `search torch --json` output without changing the existing index checksum. After the new binary indexed an appended term, both builds found it and `PRAGMA integrity_check` returned `ok`. The [concurrent write test](../xq3ywxafmprm/stress.sh) preserved all 120 appended lines and left no orphaned stamps.

## Measurements

I compared ReleaseSafe builds of `bcad770` with system SQLite 3.54.0 and this change on an Apple M6 running macOS 27.2.1 with Zig 0.17.1. The executable grew from 773,960 to 2,723,896 bytes. The table shows median wall times in milliseconds, with the system build first and the bundled build second.

| Records | Runs per build | Warm `ls` | Warm search | Search without an index |
|---|---|---|---|---|
| 100 | 11 | 3.1 / 3.3 | 3.7 / 3.3 | 4.8 / 4.7 |
| 1,000 | 11 | 4.6 / 4.3 | 4.5 / 4.2 | 19.8 / 20.4 |
| 10,000 | 7 | 19.6 / 19.3 | 20.3 / 21.0 | 181.3 / 196.0 |

Run the [benchmark](../xq3ywxafmprm/hpc_bench.py) with a fresh work directory and `system=/path/to/old bundled=/path/to/new`. It alternates builds and checks that listing and search results match.

Over 101 fresh processes per build after one warm-up, median `lorebin version` time rose from 1.686 to 1.849 ms. In a separate C program timed around the first `sqlite3_initialize()` call with `CLOCK_MONOTONIC`, the median fell from 0.312 to 0.009 ms. The program linked against the system library or the bundled ReleaseSafe object. Search performance varied with project size. I kept the 256-record cutoff because these measurements did not compare alternative thresholds.
