# Overlap the cache read with the file checks

- TYPE: task
- STATUS: CLOSED
- TAGS: performance
- FILES: src/Catalog.zig, src/Project.zig, tests/cli.sh
- SOURCE: 20261212-1sdwjjmkpa

## Findings

At 10000 settled records, a warm load in commit 8f3be97 spent about 3.4 ms listing IDs, 7.5 ms reading the cache and 8.5 ms checking and parsing records, one after the other. The cache read needs only the listed IDs, and the checks need nothing from the cache, so the two can run at once.

Running them at once on every CPU made `ls` slower, 23.5 ms to 25.1 ms. The cache read took 13 to 16 ms instead of 7.5 ms while 11 tasks stat files. Moving every allocation out of the check pass did not change that, so the shared arena is not the cause. [contention.zig](contention.zig) times the same SQLite read next to threads that either stat record files or only spin the CPU. These are the fastest of 7 runs:

| Threads beside the read | Stat files | Spin |
|---|---|---|
| 0 | 6.2 ms | 5.3 ms |
| 2 | 6.5 ms | 5.6 ms |
| 4 | 7.0 ms | 5.6 ms |
| 11 | 23.5 ms | 5.7 ms |

Stat calls slow SQLite's file reads, and busy cores do not, so the contention is in the kernel's file system code rather than in CPU scheduling. Inside `lorebin`, the total of the cache read and the checks was 20.7 ms with no checking threads, 12.0 ms with 1, 10.9 ms with 2, 9.9 ms with 4 and 14.0 ms with 11.

Listing IDs with `Dir.iterate` reads about 40 entries per system call into a 2 KiB buffer. [listing.zig](listing.zig) lists 10000 records in 3.41 ms that way, and in 2.6 ms with a 16 KiB to 256 KiB buffer. Most of the rest is the kernel reading the directory.

## Resolution (2026-12-12)

`Catalog.load` now runs two passes. In the first, up to `max_checkers` (4) tasks stat every listed file while the calling task reads the cache, and the calling task then helps finish the checks. In the second, every task parses each checked record from its cached text or from disk, as before. The stamp is still formatted from the stat taken before the file is read. After either pass, a failure returns the first error in ID order. Without that early return, a failed check left earlier slots in the checked state, and the final loop reached `unreachable`.

`Project.ids` reads directory entries through a `Dir.Reader` with a 64 KiB buffer, in batches of 256 entries.

`tests/cli.sh` now restores full owner permissions before removing its temporary directory, so a failed run that leaves a directory at mode 000 still cleans up.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 7 unit tests. A new CLI test makes the last record in ID order unreadable and expects `ls` to exit 1 with `AccessDenied`; it is skipped when running as root. The build before the early return panicked there with exit 134 ("reached unreachable code"), and the fixed build exits 1. A record that cannot be checked gave the same exit 1 and `AccessDenied` as commit 8f3be97 at 100 and 1000 records.

[bench.py](../20261212-1sdwjjmkpa/bench.py) compared ReleaseSafe builds of commit 8f3be97 and this change, on the same machine and setup as `20261212-1sdwjjmkpa`. Both printed the same `ls --json` and `search --json`. Times are medians in ms.

| Records | `ls` | Search | `ls` after one edit | `ls` without index |
|---|---|---|---|---|
| 1000 | 5.1 -> 4.8 | 5.6 -> 5.2 | 6.0 -> 6.1 | 18.0 -> 18.3 |
| 10000 | 24.3 -> 22.1 | 31.2 -> 27.0 | 30.4 -> 28.3 | 165.8 -> 163.4 |

In that run, the 100-record times came out 0.6 to 1.6 ms slower for the new build, with a load average of about 2.5 from other work on the machine. Timing the two builds alternately, 55 runs each, gave 2.67 ms and 2.69 ms for `ls` and 3.66 ms and 3.52 ms for search, so the difference was noise. The same alternating runs at 1000 records gave 4.93 ms and 4.56 ms for `ls`. An earlier run of the same comparison measured 23.6 ms to 22.2 ms for `ls` and 28.6 ms to 27.1 ms for search at 10000 records.

The gain is about 2 ms, or 6 to 9%, at 10000 records, and about 0.4 ms at 1000. `max_checkers` was tuned on this Mac; Linux was not measured, and its file system may let more threads help.

## Next step

At 10000 records, a warm `ls` now spends about 3 ms listing IDs, about 10 ms reading the cache while the files are checked, about 5 ms parsing and about 2.5 ms starting the process. Because the kernel serializes stat calls with SQLite's reads on this machine, more threads will not help. Building SQLite from source would remove most of its 1.2 to 1.7 ms start-up, which matters most below 256 records, where projects skip the cache today.
