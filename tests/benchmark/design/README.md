# What the design experiments established

Keep local retrieval, let each project decide which outside measurements to test and give a shared work queue one owner. The [saved results](results.json) cover the CLI and two test implementations of the proposed queue. The prototypes live only in this directory.

## Can an older measurement survive thousands of copies?

Yes, when it has distinguishable content and the same query priority and terms. In the [previous experiment](../corroboration/README.md), 999 reports of one run hid a differently titled report of the second run. Each project loaded 16 candidates before combining results. The new selector compares observations while the full candidate list is still available. It replaces the lowest ranked repeats in the window with the earliest unseen observations in the same group. It leaves 984 candidates deferred and preserves the local requirement in the first slot.

| Three-slot query | Runs in the other two slots | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| Earlier build, 7 reports | 2 | 2.316 | 2.575 |
| Updated build, 7 reports | 2 | 2.320 | 2.596 |
| Earlier build, 1,000 reports | 1 | 2.877 | 3.114 |
| Updated build, 1,000 reports | 2 | 2.930 | 3.299 |

The [paired test](../corroboration/pressure.cjs) rotated the order of the four cases and timed 100 CLI calls each after five warmups. The [metric control](selection.cjs) made the titles identical and changed only the accepted row count besides timestamps and IDs. Both counts survived at 17, 127, 128, 1,000 and 10,000 reports. The test straddles the 128-hit threshold for index previews. Changing the second report to an older release kept both exact release matches ahead of it. Equal reports can still represent different executions. A content hash guides ranking only.

## Which query should an agent send?

Send a focused question and allow a follow-up when information is missing. The [history replay](history.cjs) ran four wordings of 28 questions with designated sources from the [project benchmark](../project/README.md). It used an older snapshot of 137 Lorebin records and a later one of 146 as separate projects. Each build ran 448 lookups. The ordered record IDs and aggregate scores matched across builds.

| Scope and record limit | Focused question, source in first slot | Source anywhere | Whole session prompt, source anywhere | Mean tokens for focused results |
| --- | ---: | ---: | ---: | ---: |
| Local older snapshot, 3 | 26/28 | 27/28 | 17/28 | 460 |
| One connected snapshot, 3 | 26/28 | 27/28 | 17/28 | 487 |
| Both connected snapshots, 3 | 26/28 | 27/28 | 15/28 | 481 |
| Both connected snapshots, 8 | 26/28 | 27/28 | 16/28 | 944 |

The `inputs` question missed its designated source at both limits. After inspecting the miss, we tried `verification explicit inputs changed`. The source ranked first. This was a diagnostic follow-up. Token counts use `o200k_base` on IDs, revisions, titles and passage text where available. Finding any designated ID says nothing about whether an agent answered correctly. Both snapshots come from one repository and the questions were used during development.

The [discovery replay](../discovery/replay.cjs) preserved all 68 earlier query rankings. The six [transfer lookups](../transfer/recall.cjs) still retrieved the local measurement and matching release in two slots. These were offline checks of earlier experiments.

## How fast are reads while agents write?

| Updated CLI workload | Calls | Median (ms) | p95 (ms) |
| --- | ---: | ---: | ---: |
| Broad query, warm index | 100 | 2.852 | 2.951 |
| Broad query, one missing index rebuilt | 25 | 14.628 | 14.930 |
| Broad query launched alongside an edit | 100 | 3.876 | 4.145 |
| Concurrent edit | 100 | 2.477 | 2.636 |
| Selective query, 1 project | 100 | 1.725 | 1.829 |
| Selective query, 10 projects | 100 | 3.730 | 3.833 |
| Selective query, 100 projects | 100 | 19.378 | 20.005 |

The [update test](updates.cjs) used four projects and 1,000 outside observations. It alternated title and metric values in one edit. Each racing read had a consistent title and metric. All 100 checks after the edit returned the new value. The rebuild measurement removes one disposable index. Files may still be in the operating system cache. The [selective test](../transfer/scale.cjs) spreads 1,000 records across projects and searches for one unique term. Each timing includes process startup. Different test harnesses and noise can change small differences between runs.

## Which writes can agents coordinate?

The [CLI experiment](projects.cjs) used an empty executable search path and no Git repository. Of six suggested settings, three violated the receiving workload's requirements. The script ran each local workload, saved a linked measurement and disconnected. All six later local lookups recovered the tested setting and whether the original failed. This checks persistence with a scripted evaluator.

In 50 races to edit the same revision in one checkout, one command succeeded and one exited with a stale revision each time. Two separate checkouts with the same project ID and starting revision both accepted their own edits and diverged.

The [file recovery test](recovery.cjs) stopped a child process after committing a write intent, flushing a temporary file, renaming the file and committing the receipt. Each restart recovered the same closed work record and receipt, including a second retry. A fifth case inserted a different edit before recovery. The prototype returned a conflict and preserved the edit. The test assumes a single writer during materialization and covers process exit on a local filesystem. It does not simulate power loss.

The [queue prototype](authority.cjs) uses a durable SQLite transaction for each change and its retry receipt. Two [independent connections](standalone.cjs) and two [loopback clients](shared.cjs) each competed for 100 tasks. Each contest had one winner. The loopback server committed a claim, renewal, report and completion, dropped the respective replies and reopened SQLite before retry. All four requests returned the stored receipts. The test also rejected expired attempts, a previous worker's evidence for completion, failed checks, stale drafts and requests from before a restore.

The median time to receive both claim replies over loopback was 0.541 ms and p95 was 0.678 ms. Clients used simulated identities, one clock and one machine. The prototype exercises transactions and failure handling. It supplies no production authentication, remote transport protection, check runner or external side effect guarantees.

The [evidence tests](../design.test.cjs) also cover rollback before the receipt, restored sequence numbers, event identity, unit conversion and visibility of derived records. A pooled SQLite FTS5 index changed its top visible match when only hidden documents changed. A separate permitted index kept the same match. The visibility test models a grant change and offline expiry in memory. It cannot revoke data already copied by a client.

## Repeat the checks

The saved comparison used Zig 0.17.1 ReleaseFast and Node 26.13.1 on macOS arm64. From the repository root, inspect the saved report and run the automated checks.

```sh
zig build test
node --test benchmark/test/*.test.cjs tests/benchmark/*.test.cjs
node tests/benchmark/design/report.cjs
```

For fresh measurements the historical replay needs Git with the two recorded commits, `tar` and the tokenizer from `tests/benchmark/package-lock.json`. The service test binds only to a temporary loopback port. No model sessions, external service or API key are needed.

```sh
npm ci --prefix tests/benchmark
zig build -Doptimize=ReleaseFast
node tests/benchmark/design/report.cjs zig-out/bin/lorebin
node tests/benchmark/discovery/replay.cjs
node tests/benchmark/transfer/recall.cjs
node tests/benchmark/corroboration/run.cjs
```

To compare two builds, pass the earlier executable as the second path after the current binary. The saved baseline is the final build from the [corroboration experiment](../corroboration/results.json). Both comparisons identify binaries by SHA-256. The runner checks the historical results across builds before emitting the combined report.
