# Cache record text keyed by file metadata

- TYPE: task
- STATUS: CLOSED
- TAGS: performance
- FILES: src/Catalog.zig, src/index.zig, src/Project.zig, tests/cli.sh
- SOURCE: 20261212-1jve1yq5qe

## Findings

After `20261212-1jve1yq5qe`, a warm load of 10000 records still took about 55 ms, nearly all of it opening and reading files. A stat of `ID/RECORD.md` costs less than a tenth as much, and SQLite returns all 15 MB of cached text from the full-text table in about 8 ms.

Two costs shaped the design:

- Apple's system SQLite spends 1.2 to 1.7 ms in `sqlite3_initialize`, once per process; a second open in the same process takes about 0.07 ms. Before this task, `ls` never started SQLite, so a cache that needs it costs more than it saves in a small project. At 100 records the cache made `ls` 0.4 ms slower; at 1000 it made it 2.7 ms faster. By interpolation, the break-even is about 200 records.
- FTS5 reindexes a row even when an `UPDATE` changes only an `UNINDEXED` column. Updating such a column on 10000 rows took 190 to 250 ms, about as long as deleting and reinserting them (256 ms). Stamps therefore live in a plain table, where changing one does not touch the full-text index.

The first benchmark, `bench.py` from `20261211-kzsqjw6nyw`, finishes all its runs within two seconds of writing the files. Every file is then too recent to trust, so that benchmark measures only the cost of untrusted files. [bench.py](bench.py) in this record waits until the files settle.

## Resolution (2026-12-12)

The index keeps its full-text table `docs(id, revision, markdown)` and gains `stamps(doc, stamp)`, keyed by the `docs` rowid. The schema version is now 2; an index with version 1 is rebuilt the way an incompatible index already was. A stamp is the file's inode, size, modification time and change time in nanoseconds. It is null while either timestamp is less than two seconds older than the start of the command, because a second write within one timestamp tick could leave every field unchanged. Git handles "racily clean" files the same way. The change time catches tools that restore the modification time, and the inode catches files replaced by a rename.

`Catalog.load` reads the cached rows in one read-only query, then stats each listed `ID/RECORD.md` across CPUs. A record whose current stamp equals its cached stamp is parsed from the cached text; any other record is read from disk. If any record is new, changed, newly stamped or gone, `index.store` updates the index in one write transaction: changed records are reinserted into `docs`, and records whose text is unchanged only get a new stamp. A failure to read or write the index is ignored, because the cache only saves work. Projects with fewer than 256 records skip the cache and do not start SQLite, but they still compute stamps, so their rows stay consistent when the project grows.

Search still accepts a row whose revision matches even if its stamp is stale, so a read-only cache keeps serving queries. A write through search also refreshes stamps. The stamp of a record is taken before its file is read, so a write between the two leaves an older stamp in the index and the next load reads the file again.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 7 unit tests. A unit test in `src/Catalog.zig` drives `loadRecord` with a clock ten seconds ahead. A matching stamp returns the cached text, an in-place rewrite that keeps the inode returns the new text, and with the real clock a just-written file is read from disk even when the cached stamp is also null. The unit test in `src/index.zig` checks that the cache returns the stored text, reports rows for unlisted IDs, and rebuilds an incompatible schema. `tests/cli.sh` lists a 300-record project twice, edits one record and deletes another, and checks the listing and a search. The previous binary fails that test because it creates no index.

Run by hand: a same-size in-place edit after the stamp was trusted (same inode, same size) showed up in `ls` and `search`. Through creation, settling, a deletion and an edit, `docs` and `stamps` kept one stamp per row with no orphans. Eight concurrent loops of `append`, `ls` and `search` on a 1000-record project, 15 rounds each, produced no failures. All 120 appended lines were in the files and in the search results, and the index had 1000 rows and 1000 stamps. This repository's own version 1 index was replaced by version 2 on the next search with nothing on stderr.

[bench.py](bench.py) compared ReleaseSafe builds of commit a767c8a and this change on the same machine as before: Apple M6, macOS 27.2.1, APFS, Zig 0.17.1, system SQLite 3.54.0, warm file cache. It runs 21 times, or 11 at 10000 records, and checks that both binaries print the same `ls --json` and `search --json`. Times are medians in ms.

| Records | `ls` | Search | `ls` after one edit | `ls` without index | Search without index |
|---|---|---|---|---|---|
| 100 | 2.8 -> 2.8 | 3.9 -> 3.8 | 2.7 -> 2.7 | 2.9 -> 3.0 | 4.9 -> 4.9 |
| 1000 | 8.2 -> 5.4 | 9.8 -> 5.8 | 8.1 -> 6.3 | 8.5 -> 18.3 | 17.6 -> 19.1 |
| 10000 | 61.1 -> 23.6 | 67.7 -> 28.7 | 61.4 -> 29.9 | 65.4 -> 161.2 | 154.8 -> 166.3 |

`ls` without an index is slower because it now builds the index, which happens once after a clone or after the cache is removed. After every one of 10000 files was touched, as a checkout does, `ls` took 71 to 92 ms during the two-second window, 120 ms on the first run after it, while it re-stamped every row, and 23 ms after that.

Linux was not measured. A Linux kernel may give file timestamps a coarser resolution than APFS, which the two-second window covers, but the gain from threads and the cost of starting SQLite there are unknown.

## Next step

At 10000 records, a warm `ls` spends about 3.4 ms listing and sorting IDs, 8 ms reading the cache including SQLite's start-up, and 8.5 ms checking and parsing records. Reading the cache while the tasks stat the files would overlap the first two. Building SQLite from source instead of linking the system library would remove most of the 1.2 to 1.7 ms start-up and let projects under 256 records use the cache too; that is a build decision to make first.
