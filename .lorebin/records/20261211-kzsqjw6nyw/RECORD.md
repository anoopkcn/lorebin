# Measure search cost as the number of records grows

- TYPE: task
- STATUS: CLOSED
- TAGS: performance
- FILES: src/Catalog.zig, src/index.zig

## Findings

`Catalog.load` reads and parses each record before `index.refresh` compares revisions in SQLite. An unchanged index avoids rewriting rows, but each search still reads the Markdown. The cost of this work has not been measured.

## Next step

Use a ReleaseSafe build and generated Markdown in a temporary project. Compare the first search, a repeat with no changes and a search after editing one record at 100, 1000 and 10000 records. Record the machine, filesystem, Zig and SQLite versions, run count and median elapsed time. Check result IDs and excerpts before recommending a cache change.

## Measurements (2026-12-12)

[bench.py](bench.py) generates task records of about 1.5 KB each, with three sections and a rare term in five of them. It then times `ls` and `search zircon --json` with a ReleaseSafe build of commit 8a79120. Every search result was checked: it returned exactly the five expected IDs, and each excerpt line contained the term. "First search" deletes `.lorebin/cache` before each run. "After one edit" appends a line to one record before each run. The OS file cache was warm; a cold cache after reboot was not measured.

Environment: Apple M6, 12 cores, 24 GiB, macOS 27.2.1, APFS on the internal SSD, Zig 0.17.1, system SQLite 3.54.0 (`/usr/lib/libsqlite3.dylib`). Each size ran 21 times, except 10000 records, which ran 11 times.

| Records | Markdown | Index | `ls` | First search | Repeat search | After one edit |
|---|---|---|---|---|---|---|
| 100 | 0.15 MB | 0.29 MB | 3.5 ms | 6.4 ms | 4.4 ms | 4.6 ms |
| 1000 | 1.5 MB | 2.6 MB | 19.6 ms | 36.5 ms | 22.0 ms | 22.2 ms |
| 10000 | 15.3 MB | 26.9 MB | 220 ms | 359 ms | 228 ms | 232 ms |

The times are medians of wall-clock time. Cost grows linearly at about 22 microseconds per record. A repeat search costs 1 to 8 ms more than `ls`, so `Catalog.load` accounts for about 97% of a warm search at 10000 records. The SQLite revision check and query are small, and updating one changed row adds under 4 ms. Building the index from scratch adds about 60% to the search.

The catalog load is dominated by system calls, not parsing. `/usr/bin/time -l` on `ls` with 10000 records reported 0.19 s of system time and 0.02 s of user time. A Python loop that lists and reads the same 10000 files takes 104 ms. `Project.read` opens the record directory, opens `RECORD.md`, reads through an unbuffered reader and closes both, which is about twice the calls of that loop.

## Resolution (2026-12-12)

No cache change is recommended now. Projects with hundreds to a few thousand records search in 4 to 22 ms, and the index already avoids rewriting unchanged rows. A cache of parsed records would still need one `stat` per record to detect edits, so it would remove at most part of the system-call cost and would add invalidation bugs.

If projects with around 10000 records matter, first cut the per-record calls in `Project.read`. For example, open `ID/RECORD.md` in one call while still refusing symlinks, and read with a buffer sized from the file. That would also speed up `ls`, `ready` and `context`. The size of that gain has not been measured.
