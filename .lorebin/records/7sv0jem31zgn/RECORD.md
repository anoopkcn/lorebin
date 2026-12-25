# Cut the per-record cost of loading the catalog

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T01:11:31.132Z
- TAGS: performance
- FILES: src/Project.zig, src/Catalog.zig, tests/cli.sh
- ACTION: {"id":"7sv0jem31zgn","action":"create","statement":"7c1226bf283b18de598131cd11a09d630d0e7be3fe921ec60d5cab25ac0b3e51","created":{"at":"2026-12-12T01:11:31.132Z"},"data":{}}
- ACTION: {"id":"import-7sv0jem31zgn","action":"close","statement":"7c1226bf283b18de598131cd11a09d630d0e7be3fe921ec60d5cab25ac0b3e51","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

The old `Catalog.load` failed every listing and search with `ReadFailed` when a `RECORD.md` was a directory. `openFile` accepts a directory, and the buffered reader turned the later `EISDIR` into `ReadFailed`, which the loader did not skip. `show` already treated such a record as missing.

## Lessons from hay

`~/develop/hay` is a fuzzy finder that stays interactive on a million lines. Two of its techniques carry over.

- It spreads independent work across CPUs with `Io.Group.concurrent` and an atomic counter that hands out the next piece, and the calling thread works too. If no thread is free, the tasks that run take every piece. `Catalog.load` now does the same per record.
- It avoids wasted allocations and copies. Records are now read into a reused 64 KiB buffer per task and copied once into the arena at their exact size.

Its file mapping and vector scans do not apply. Mapping costs more than reading for files of about 1.5 KB, and parsing is not the bottleneck.

## Resolution (2026-12-12)

`Project.readListed` opens `ID/RECORD.md` in one call, refusing a symlinked `RECORD.md` as before. It does not open the ID directory, because `Project.ids` lists only entries whose directory listing reports a directory, so a symlinked ID directory never reaches it. `Project.read` keeps the separate directory open, because `resume` passes it dependency targets taken from record text. Both, and `Project.update`, read through `readAll`, which fills a 64 KiB buffer and falls back to a growing list for a larger file.

`Catalog.load` starts one task per 64 records, up to the CPU count. Each task claims the next ID from an atomic counter and writes its result into that ID's slot, so the catalog keeps ID order. After a hard error the tasks stop claiming, and `load` returns the first error in ID order. Every claimed slot finishes, so no unclaimed slot comes before the failure. `Record.parse` shares the project arena across tasks, which Zig 0.17 makes thread-safe over a thread-safe child allocator. A `RECORD.md` directory is now skipped like a missing file.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 6 unit tests. `tests/cli.sh` now checks that a record of about 106 KB is found by a term on its last line, and that a `RECORD.md` directory leaves `ls` working and makes `show` exit 3. With the binary built before this task, the suite fails at that `ls` with `ReadFailed`. On a copy of the 1000-record project with one record grown to 116 KB, both binaries printed the same `ls` output. With a `RECORD.md` directory added as well, the old binary failed `ls` and `search` with `ReadFailed`, and the new one found the term at the end of the large record.
