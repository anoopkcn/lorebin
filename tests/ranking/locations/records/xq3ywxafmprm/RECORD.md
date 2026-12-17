# Test and benchmark record loading on JUPITER and JURECA

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T01:53:40.277Z
- TAGS: performance
- FILES: src/Catalog.zig, tests/cli.sh
- SOURCE: hks98fx92474

## Setup

The runs used the login nodes `jpbl-s01-03` of JUPITER (aarch64, RHEL 9.9, 72 CPUs) and `jrlogin08` of JURECA (x86_64, Rocky Linux 9.9, 256 CPUs), both with the system SQLite 3.34.1 and Zig 0.17.1 installed under `$SCRATCH_atmlaml/$USER/lorebin-test`. Projects lived on GPFS scratch (`/e/scratch` and `/p/scratch`) and, for comparison, in local ext4 `/tmp`. GPFS stores nanosecond timestamps. Both login nodes limit each user's slice to 20 CPUs' worth of time (`cpu.max` 2000000 100000) and 4096 tasks, while `nproc` reports every CPU. The JUPITER node had a load average near 240 from root monitoring processes stuck in uninterruptible sleep on a hung mount, but its CPUs were idle.

[login.sh](login.sh) builds the commits 9a174ea (original), a767c8a (one open each), 8f3be97 (cache) and the overlap change of `hks98fx92474` as ReleaseSafe, runs the tests, runs [hpc_bench.py](hpc_bench.py) and then [stress.sh](stress.sh). [cap.sh](cap.sh) compares the cap below with the cache and overlap builds. `hpc_bench.py` interleaves the builds within every run, starting with a different one each time, so that load from other users affects them alike. It also checks that every build finds a same-size in-place edit and each appended edit at once, and that all builds print the same `ls --json` and `search --json`.

## Findings

`zig build test` passed on both machines. Run with its temporary files on GPFS scratch, `tests/cli.sh` failed at the test that makes a record directory mode 000 and expects `ls` to fail with `AccessDenied`. GPFS lets the owner open a file inside a mode-000 directory (`cat` succeeds; only listing is refused), so `lorebin` read the record as it should. The stress test of eight concurrent append, `ls` and `search` loops kept all 120 lines on both machines, and left 1000 docs, 1000 stamps and no orphaned stamps in the index.

`Catalog.load` started one task per 64 records up to the CPU count: 72 tasks on JUPITER and 157 on JURECA at 10000 records. Pinned to 20 CPUs with `taskset`, the overlap build loaded 10000 records on scratch in 84 ms on JUPITER and 131 ms on JURECA, against 216 ms and 189 ms through `taskset` with every CPU. At 10000 records on JUPITER the multi-threaded a767c8a (538 ms) was twice as slow as the single-threaded original (265 ms). Whether the kernel throttled the slice or the threads only contended was not checked.

## Resolution (2026-12-12)

`Catalog.load` now starts at most `max_tasks` (4) tasks, the calling one included, in both passes. This replaces the CPU count and the separate `max_checkers` limit. On APFS, reading stopped scaling at four threads (`7sv0jem31zgn`), so more threads were never useful.

The mode-000 test in `tests/cli.sh` now runs only when `cat` cannot read the record, which also covers running as root.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 7 unit tests on this Mac. With the corrected `tests/cli.sh`, the CLI tests passed on both login nodes, both with temporary files on scratch and in `/tmp`.

Medians in ms from `cap.sh` for the cache build, the uncapped overlap build and the capped build, in that order:

| Machine | Where | Records | `ls` | Search | `ls` after one edit | `ls` without index |
|---|---|---|---|---|---|---|
| JUPITER | scratch | 1000 | 8.4 / 8.4 / 8.2 | 11.4 / 11.4 / 11.1 | 15.7 / 15.9 / 15.5 | 36.6 / 37.4 / 33.3 |
| JUPITER | scratch | 10000 | 178.0 / 178.3 / 83.7 | 209.1 / 199.9 / 78.0 | 229.8 / 219.8 / 87.6 | 764.5 / 759.1 / 340.0 |
| JUPITER | /tmp | 10000 | 197.6 / 176.9 / 34.5 | 149.9 / 189.9 / 42.9 | 169.9 / 159.9 / 44.6 | 255.8 / 194.9 / 183.4 |
| JURECA | scratch | 1000 | 24.4 / 24.8 / 19.4 | 27.9 / 28.5 / 24.2 | 41.5 / 44.2 / 36.1 | 57.3 / 58.8 / 59.5 |
| JURECA | scratch | 10000 | 182.9 / 183.7 / 131.4 | 180.3 / 170.8 / 124.1 | 186.8 / 189.2 / 135.7 | 593.2 / 603.6 / 496.9 |
| JURECA | /tmp | 10000 | 150.9 / 132.9 / 98.3 | 125.2 / 130.3 / 90.8 | 145.6 / 129.0 / 95.3 | 369.7 / 379.0 / 341.4 |

At 100 records the three builds were within 0.5 ms of each other on both machines. On this Mac (12 CPUs), the cap cost about 1 ms at 10000 records: `ls` took 21.8 ms uncapped and 23.1 ms capped, search 26.4 ms and 27.6 ms. The overlap of `hks98fx92474` made no measurable difference on either login node.

## Unexplained costs

Three costs on these machines remain unexplained. On GPFS, the first `ls` after an edit rewrites the index and takes about 7 ms longer than a plain `ls` at 1000 records on JUPITER and 17 ms longer on JURECA. Building the index for a search at 100 records took 12 ms in 9a174ea and 26 ms in 8f3be97 on JUPITER, and 22 ms and 40 ms on JURECA; the stamps table or an extra transaction may sync more often. JURECA is slow even in `/tmp`: `ls` of 100 records takes about 8 ms there, against 3 ms on JUPITER and this Mac, and 10000 records still take 98 ms.
