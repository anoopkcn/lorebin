# Connected recall kept the second measurement among 10000 reports with three slots

- TYPE: observation
- CREATED: 2026-12-18T18:12:49.451Z
- UPDATED: 2026-12-18T18:12:49.451Z
- FILES: src/recall_query.zig, src/preview.zig, tests/benchmark/design/README.md, tests/benchmark/design/results.json
- SOURCE: 2a9ms28dp22z
- BASED-ON: gcztq9hvsa9x
- COMMAND: node tests/benchmark/design/report.cjs
- METRIC: maxReports=10000
- METRIC: deferredAt1000=984
- METRIC: beforeP95Ms=3.114
- METRIC: afterP95Ms=3.299
- METRIC: concurrentP95Ms=4.145
- METRIC: rebuildP95Ms=14.930
- METRIC: historicalQuestions=28
- METRIC: foundInThree=27
- METRIC: foundInEight=27
- METRIC: pastQueries=68
- METRIC: changed=0

At the ranking cutoff, the selector replaces repeats with distinguishable observations that have the same priority and query terms. The control changed only the measurement besides timestamps and IDs, then put the different result on an older release. Selection preserved the distinct count in the first case and both exact release matches in the second. Ordering content cannot prove the identity of a run.

The historical comparison found a designated source for the same 27 questions with three or eight records. A follow-up chosen after inspecting the miss found the source first. All 68 previous discovery queries kept their rankings. In a separate test, all 100 reads after an edit returned the new value.

## Applicability

ReleaseFast on macOS arm64 with Zig 0.17.1 and Node 26.13.1. The pressure test kept a local requirement first and used the other two slots for reports. The timing comparison used 1000 reports. Two snapshots of Lorebin supplied the historical records.
