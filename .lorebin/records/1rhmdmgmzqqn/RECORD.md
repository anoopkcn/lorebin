# Cache record text keyed by file metadata

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T01:20:45.975Z
- TAGS: performance
- FILES: src/Catalog.zig, src/index.zig, src/Project.zig, tests/cli.sh
- SOURCE: 7sv0jem31zgn
- ACTION: {"id":"1rhmdmgmzqqn","action":"create","statement":"a67043704c39b64bb33a807290e2ae317ddb78834aafd3a387cd9e6842f2b636","created":{"at":"2026-12-12T01:20:45.975Z"},"data":{}}
- ACTION: {"id":"import-1rhmdmgmzqqn","action":"close","statement":"a67043704c39b64bb33a807290e2ae317ddb78834aafd3a387cd9e6842f2b636","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

Opening SQLite adds startup time to `ls`. FTS5 reindexes a row even when an `UPDATE` changes only an `UNINDEXED` column. Stamps therefore live in a plain table, where changing one does not touch the full-text index.

## Resolution (2026-12-12)

The index keeps its full-text table `docs(id, revision, markdown)` and gains `stamps(doc, stamp)`, keyed by the `docs` rowid. The schema version is now 2; an index with version 1 is rebuilt the way an incompatible index already was. A stamp is the file's inode, size, modification time and change time in nanoseconds. It is null while either timestamp is less than two seconds older than the start of the command, because a second write within one timestamp tick could leave every field unchanged. Git handles "racily clean" files the same way. The change time catches tools that restore the modification time, and the inode catches files replaced by a rename.

`Catalog.load` reads the cached rows in one read-only query, then stats each listed `ID/RECORD.md` across CPUs. A record whose current stamp equals its cached stamp is parsed from the cached text; any other record is read from disk. If any record is new, changed, newly stamped or gone, `index.store` updates the index in one write transaction: changed records are reinserted into `docs`, and records whose text is unchanged only get a new stamp. A failure to read or write the index is ignored, because the cache only saves work. Projects with fewer than 256 records skip the cache and do not start SQLite, but they still compute stamps, so their rows stay consistent when the project grows.

Search still accepts a row whose revision matches even if its stamp is stale, so a read-only cache keeps serving queries. A write through search also refreshes stamps. The stamp of a record is taken before its file is read, so a write between the two leaves an older stamp in the index and the next load reads the file again.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 7 unit tests. A unit test in `src/Catalog.zig` drives `loadRecord` with a clock ten seconds ahead. A matching stamp returns the cached text, an in-place rewrite that keeps the inode returns the new text, and with the real clock a just-written file is read from disk even when the cached stamp is also null. The unit test in `src/index.zig` checks that the cache returns the stored text, reports rows for unlisted IDs, and rebuilds an incompatible schema. `tests/cli.sh` lists a 300-record project twice, edits one record and deletes another, and checks the listing and a search. The previous binary fails that test because it creates no index.

Run by hand: a same-size in-place edit after the stamp was trusted (same inode, same size) showed up in `ls` and `search`. Through creation, settling, a deletion and an edit, `docs` and `stamps` kept one stamp per row with no orphans. Eight concurrent loops of `append`, `ls` and `search` on a 1000-record project, 15 rounds each, produced no failures. All 120 appended lines were in the files and in the search results, and the index had 1000 rows and 1000 stamps. This repository's own version 1 index was replaced by version 2 on the next search with nothing on stderr.
