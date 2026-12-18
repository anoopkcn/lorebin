# Can Lorebin tell a copy from an independent measurement?

**Two independent SQLite imports and two reports of a single import produced byte-identical Lorebin records.** The [case generator](cases.cjs) controls which execution each report describes. A reader with only the stored records cannot tell these cases apart. Counting reports can overstate the evidence. Merging matching reports can hide a reproduction.

A shared origin is ambiguous too. In a separate [CLI regression test](../../memory.sh), two accepted suggestions cite one task and report durations of 18 and 24 seconds. The earlier connected lookup returned only 18 and reported zero omissions. The updated lookup returns both values when they fit and reports an omission when the limit is one.

## What survives retrieval?

The [runner](run.cjs) builds 13 isolated cases with 38 reports of 22 executions. Each execution submits eight rows to a fresh in-memory SQLite database. A duplicate key in one input leaves seven accepted rows. One deliberately mistranscribed report says seven even though the run accepted eight. That gives 23 distinct pairs of execution and reported value. Keeping both accounts of the disputed run lets a reader investigate it.

With room for 16 records and 2,400 passage bytes, every case fits. The first and third rows below come from [saved CLI rankings](results.json). The other rows simulate grouping the same reports in memory.

| Method | Reports shown | Distinct pairs shown | Pairs lost | Extra copies shown |
| --- | ---: | ---: | ---: | ---: |
| Earlier connected recall, grouped by origin | 32 | 20 | 3 | 12 |
| Merge equal titles, bodies, counts and releases | 19 | 18 | 5 | 1 |
| Updated connected recall | 38 | 23 | 0 | 15 |
| Group by supplied execution ID and reported count | 23 | 23 | 0 | 0 |

Grouping by origin hid a second run with the same result, a second run with a different result and the transcription error. Grouping by content also missed a reworded copy. [Connected recall](../../../src/connected_recall.zig) now uses similarity only to order observations. Within consecutive observations with the same priority and matching query terms, it shows the first instance of each distinct record before repeats. The comparison ignores creation time, update time and origin in the header. It preserves the body, metrics, conditions and other metadata. Reworded copies can still take multiple slots.

The last row gets extra information. The generator assigns a producer and sequence number to each run within a case. Copies carry the same pair. The prototype identified 20 runs, left two reports with missing IDs unclassified and flagged the two values for one ID as a conflict. The generator supplies trustworthy IDs by construction. Lorebin does not store or authenticate them. Distinct executions alone cannot establish that the methods or data are independent.

## What fits beside a local requirement?

With three slots, the local requirement takes the first. In `lateCopies`, one import has six reports and the other has one. The earlier ranking spent both remaining slots on the same run. The updated ranking shows both runs. When both runs already fit in `crowded`, they stay visible. In `competingVersions`, two equal reports for the requested `r3` release stay ahead of the older `r2` result. Moving all repeated observations to the end would fail that check.

Replaying the [68 earlier queries](../discovery/README.md) produced no changes to the saved rankings. This experiment ran the CLI and the workload locally. It did not run new agent sessions.

The [larger test](pressure.cjs) adds copies to the same project. With 1,000 reports, the initial ranking loads 16 and defers 984, including the second run. Reordering those 16 cannot recover it. The more specific query `quartz replay` returns the second run in slot two. With the original query `quartz`, increasing `--limit` to 1,001 places it in slot three under the same byte budget. The specific query assumes the reader knows the extra word.

The [subsequent experiment](../design/README.md) changed which 16 candidates make the cutoff. The current CLI recovers both runs with the original three-slot query. The timings and rankings here describe the earlier builds identified in `results.json`.

| Reports | Runs in three slots before / after | Earlier p50 / p95 (ms) | Updated p50 / p95 (ms) |
| ---: | ---: | ---: | ---: |
| 7 | 1 / 2 | 2.311 / 2.400 | 2.324 / 2.417 |
| 1,000 | 1 / 1 | 2.870 / 2.963 | 2.881 / 3.017 |

The [timings](pressure.json) cover the broad three-slot query only. Each cell uses 100 local CLI calls after five warmups, rotating the order of the four cases. Times include process startup and reading JSON output. Both binaries used Zig 0.17.1 ReleaseFast on macOS arm64 with warm indexes and no concurrent writers. Small differences in one run do not establish a performance change.

## Reproduce the checks

Use Node with `node:sqlite`. From the repository root, regrade the saved rankings, run the tests and measure the current build.

```sh
node tests/benchmark/corroboration/report.cjs
node --test tests/benchmark/corroboration.test.cjs
zig build -Doptimize=ReleaseFast
node tests/benchmark/corroboration/run.cjs
node tests/benchmark/corroboration/pressure.cjs
node tests/benchmark/discovery/replay.cjs
```

The saved comparison identifies two development builds by SHA-256. To compare two available binaries, set `BEFORE` and `AFTER` to their paths. The runner checks project IDs, passages, conditions, counts and coverage. It verifies the three-slot result against the longer ranking before saving the report IDs. The grader rebuilds each case and checks its contents against the saved digest.

```sh
out=$(mktemp -d)
node tests/benchmark/corroboration/run.cjs "$BEFORE" "$out/before.json"
node tests/benchmark/corroboration/run.cjs "$AFTER" "$out/after.json"
node tests/benchmark/corroboration/report.cjs "$out/before.json" "$out/after.json" "$out/results.json"
node tests/benchmark/corroboration/pressure.cjs "$BEFORE" "$AFTER"
```
