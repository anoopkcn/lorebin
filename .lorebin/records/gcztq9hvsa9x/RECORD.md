# Connected recall preserved all 23 distinct pairs of run and reported value in 13 controlled cases

- TYPE: observation
- CREATED: 2026-12-18T17:19:48.919Z
- UPDATED: 2026-12-18T17:19:48.919Z
- FILES: tests/benchmark/corroboration/README.md, tests/benchmark/corroboration/results.json, tests/benchmark/corroboration/pressure.json, src/connected_recall.zig
- SOURCE: n00q86fd641c
- BASED-ON: ygj5pzq5495z
- COMMAND: node tests/benchmark/corroboration/report.cjs && node tests/benchmark/corroboration/pressure.cjs
- METRIC: cases=13
- METRIC: executions=22
- METRIC: reports=38
- METRIC: uniqueRunValues=23
- METRIC: lostByOrigin=3
- METRIC: lostByContent=5
- METRIC: lostAfter=0
- METRIC: repeatsAfter=15
- METRIC: queriesReplayed=68
- METRIC: rankingsChanged=0

Two reports of one import and reports of two separate imports produced identical stored records. Grouping by origin hid measurements from a shared task and a conflicting account of one run. Connected recall now orders repeated observations after distinct ones with the same priority and matching terms. It keeps all reports available. Only the experimental producer IDs let the grader group copies and flag conflicting values for one execution.

With three slots, the second run surfaced among seven reports. At 1000 reports it fell outside the first 16 candidates. Adding the word "replay" or increasing the record limit recovered it. The broad query took 3.017 ms at p95 across 100 warm calls with the updated ReleaseFast build.

## Applicability

Synthetic SQLite imports, one local requirement and three connected projects. Each of the 13 cases fits within 16 records and 2400 passage bytes. The separate timing test used a three-record limit and warm indexes on macOS arm64.
