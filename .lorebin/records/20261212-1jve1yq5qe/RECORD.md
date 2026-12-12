# Cut the per-record cost of loading the catalog

- TYPE: task
- STATUS: CLOSED
- TAGS: performance
- FILES: src/Project.zig, src/Catalog.zig, tests/cli.sh
- SOURCE: 20261211-kzsqjw6nyw

## Findings

Opening files, not parsing, sets the cost of `Catalog.load`. [read_bench.zig](read_bench.zig) reads the 10000 generated records from [bench.py](../20261211-kzsqjw6nyw/bench.py) in several ways and reports the fastest of 9 runs. Each run parses every record, as `Catalog.load` does.

| Variant | 1 thread | 4 threads |
|---|---|---|
| `Project.read` before this task | 207 ms | 98 ms |
| Open the directory, then `RECORD.md`, then read until EOF | 212 ms | 95 ms |
| One open of `ID/RECORD.md`, then read until EOF | 115 ms | 52 ms |
| The same, without parsing | 100 ms | 48 ms |
| One stat of `ID/RECORD.md` and no read | 8.6 ms | 4.1 ms |

Opening the record directory costs about as much as opening and reading the file, so dropping it halves the time. The extra `fstat` and `pread` calls of the old buffered reader cost little. Treating a short read as the end of the file would save only 2 ms, so the reader still reads until a read returns nothing. Parsing takes about 15 ms of the 115.

Threads help until four of them; 8, 12 and 16 threads take the same 52 ms. On this machine the kernel seems to serialize lookups in the shared `records` directory beyond that. At 100 records, 4 threads still cut 1.3 ms to 0.5 ms.

The old `Catalog.load` failed every listing and search with `ReadFailed` when a `RECORD.md` was a directory. `openFile` accepts a directory, and the buffered reader turned the later `EISDIR` into `ReadFailed`, which the loader did not skip. `show` already treated such a record as missing.

## Lessons from hay

`~/develop/hay` is a fuzzy finder that stays interactive on a million lines. Three of its techniques carry over:

- It spreads independent work across CPUs with `Io.Group.concurrent` and an atomic counter that hands out the next piece, and the calling thread works too. If no thread is free, the tasks that run take every piece. `Catalog.load` now does the same per record.
- It avoids wasted allocations and copies. Records are now read into a reused 64 KiB buffer per task and copied once into the arena at their exact size.
- It measures with a separate benchmark that reports the fastest of several runs and checks the results against a plain implementation. `bench.py` checks result IDs and excerpts in the same spirit.

Its file mapping and vector scans do not apply. Mapping costs more than reading for files of about 1.5 KB, and parsing is not the bottleneck.

## Resolution (2026-12-12)

`Project.readListed` opens `ID/RECORD.md` in one call, refusing a symlinked `RECORD.md` as before. It does not open the ID directory, because `Project.ids` lists only entries whose directory listing reports a directory, so a symlinked ID directory never reaches it. `Project.read` keeps the separate directory open, because `resume` passes it dependency targets taken from record text. Both, and `Project.update`, read through `readAll`, which fills a 64 KiB buffer and falls back to a growing list for a larger file.

`Catalog.load` starts one task per 64 records, up to the CPU count. Each task claims the next ID from an atomic counter and writes its result into that ID's slot, so the catalog keeps ID order. After a hard error the tasks stop claiming, and `load` returns the first error in ID order. Every claimed slot finishes, so no unclaimed slot comes before the failure. `Record.parse` shares the project arena across tasks, which Zig 0.17 makes thread-safe over a thread-safe child allocator. A `RECORD.md` directory is now skipped like a missing file.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 6 unit tests. `tests/cli.sh` now checks that a record of about 106 KB is found by a term on its last line, and that a `RECORD.md` directory leaves `ls` working and makes `show` exit 3. With the binary built before this task, the suite fails at that `ls` with `ReadFailed`. On a copy of the 1000-record project with one record grown to 116 KB, both binaries printed the same `ls` output. With a `RECORD.md` directory added as well, the old binary failed `ls` and `search` with `ReadFailed`, and the new one found the term at the end of the large record.

`bench.py` from `20261211-kzsqjw6nyw` ran against ReleaseSafe builds of commit 9a174ea with and without this change. The setup was the same as in that record: Apple M6, 12 cores, macOS 27.2.1, APFS, Zig 0.17.1, SQLite 3.54.0, warm file cache, and 21 runs, or 11 at 10000 records. Every search returned the expected five IDs and excerpts. The times are medians.

| Records | `ls` before | `ls` after | Repeat search before | Repeat search after | First search before | First search after |
|---|---|---|---|---|---|---|
| 100 | 3.5 ms | 2.7 ms | 4.5 ms | 3.7 ms | 6.6 ms | 5.1 ms |
| 1000 | 19.1 ms | 8.0 ms | 21.3 ms | 9.7 ms | 36.4 ms | 17.9 ms |
| 10000 | 220 ms | 61 ms | 227 ms | 67 ms | 359 ms | 158 ms |

A search after one edit stays within 1 ms of a repeat search. Linux was not measured, so the gain from threads there is unknown. A cold file cache was not measured either.

## Next step

A stat costs less than a tenth of an open and a read, which corrects the earlier record's estimate that a cache would remove only part of the system-call cost. A cache of record text keyed by each file's size, modification time, change time and inode might cut a warm 10000-record load from about 55 ms to 10 or 20 ms, leaving one stat per record, parsing and the cache reads. That estimate has not been measured. The SQLite index could hold that text. It would need Git's handling of files changed within the timestamp resolution. Decide whether projects that large are expected before building it.
