# Synchronize the search index with Markdown records

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-13T03:04:29.899Z
- TAGS: performance
- FILES: src/index.zig, src/main.zig, tests/cli.sh
- SOURCE: yyh87k8yfjjj

## Resolution

Ordinary searches use SQLite without enumerating records. Run `lorebin sync` after editing Markdown directly or switching Git branches. Use `lorebin search --refresh QUERY` to refresh every checkout in that search. The first search or sync builds the index from all records. The sync counts describe records added to, changed in or removed from the index.

Lorebin serializes record saves and index refreshes within a checkout. It removes `.lorebin/cache/index.ready` before publishing a record and restores it after SQLite commits the update for that record. If the process stops between those steps, the next search checks the Markdown files before serving results. A failed sync rolls back changes to an existing valid index. Commands such as `ls` and `doctor` still read current records without publishing a new search index.

## Findings

On the Apple M6, finding five matches in 100,000 generated records took a median of 3.16 ms with an existing index. In the earlier run recorded in `yyh87k8yfjjj`, Lorebin 0.4.0 checked all files on each search and took 145.50 ms for the same query. The two measurements came from separate runs on this Mac.

With one same-size Markdown edit, searching with `--refresh` took 131.89 ms. The broad search matched 96,764 records and took 145.36 ms without a refresh. Building the index and finding five matches took 2,836.08 ms. The [raw samples](results.jsonl) cover 11 runs per case at 100, 1,000, 10,000 and 100,000 records.

## Reproduce the measurements

On December 13, 2026, the [benchmark](../yyh87k8yfjjj/bench.py) ran on a 12-core Apple M6 with 24 GiB of memory, macOS 27.2.1, local APFS storage, Zig 0.17.1 and Python 3.15.0. Use the development source containing this record. The version string still reads 0.4.0. The released 0.4.0 binary predates `sync`.

```sh
zig build -Doptimize=ReleaseSafe
python3 .lorebin/records/yyh87k8yfjjj/bench.py zig-out/bin/lorebin
```

The [generator](../sy4zby8j0r9z/bench.py) creates one temporary project per size. Each trial starts a fresh CLI process for each search and captures its JSON output. The operating system's file cache stays warm. The benchmark searches for `zircon`, then `cache`, then swaps `failed` and `passed` in one matching file and searches for `zircon` with `--refresh`. Finally, it deletes the index and repeats the first search. Each selective search must return all five expected IDs. The refresh must find the edit, and the rebuild must return identical JSON.

## Verification

`zig build test` and the macOS smoke test passed. The CLI tests cover direct edits, concurrent updates, failed refreshes, deleted records, cross-project refreshes, a missing index, an interrupted save and a failed SQLite write. In a separate test, 20 concurrent create, append and close sequences with five syncs produced 20 searchable closed tasks. The next sync reported no outstanding changes. The Windows x64 build compiled. I did not run it on Windows.

All 16 medians and eight file sizes in the documentation matched the raw results. In Chrome, the chart, labels and tables fit at 13 widths from 320 to 1,440 pixels. The legend stayed clear of the plotted series and labels for each selection.
