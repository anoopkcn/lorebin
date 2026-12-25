# Connected recall kept the second measurement among 10000 reports with three slots

- TYPE: note
- CREATED: 2026-12-18T18:12:49.451Z
- UPDATED: 2026-12-18T18:12:49.451Z
- FILES: src/recall_query.zig, src/preview.zig, tests/benchmark/design/README.md, tests/benchmark/design/results.json
- SOURCE: 2a9ms28dp22z
- BASED-ON: gcztq9hvsa9x
- COMMAND: node tests/benchmark/design/report.cjs
- DATA: {"maxReports":10000,"deferredAt1000":984,"beforeP95Ms":3.114,"afterP95Ms":3.299,"concurrentP95Ms":4.145,"rebuildP95Ms":14.93,"historicalQuestions":28,"foundInThree":27,"foundInEight":27,"pastQueries":68,"changed":0}
- ACTION: {"id":"876e4h95ncv7","action":"create","statement":"086bdda27b167575cbc527b39e1da8be636ce6bd746f6ef282e23aa11748727f","created":{"at":"2026-12-18T18:12:49.451Z"},"data":{"command":"node tests/benchmark/design/report.cjs"}}

At the ranking cutoff, the selector replaces repeats with distinguishable observations that have the same priority and query terms. The control changed only the measurement besides timestamps and IDs, then put the different result on an older release. Selection preserved the distinct count in the first case and both exact release matches in the second. Ordering content cannot prove the identity of a run.

The historical comparison found a designated source for the same 27 questions with three or eight records. A follow-up chosen after inspecting the miss found the source first. All 68 previous discovery queries kept their rankings. In a separate test, all 100 reads after an edit returned the new value.

## Applicability

ReleaseFast on macOS arm64 with Zig 0.17.1 and Node 26.13.1. The pressure test kept a local requirement first and used the other two slots for reports. The timing comparison used 1000 reports. Two snapshots of Lorebin supplied the historical records.
