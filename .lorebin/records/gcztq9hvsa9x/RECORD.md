# Connected recall preserved all 23 distinct pairs of run and reported value in 13 controlled cases

- TYPE: note
- CREATED: 2026-12-18T17:19:48.919Z
- UPDATED: 2026-12-22T01:04:59.995Z
- FILES: tests/benchmark/corroboration/README.md, tests/benchmark/corroboration/results.json, tests/benchmark/corroboration/pressure.json, src/connected_recall.zig
- COMMAND: node tests/benchmark/corroboration/report.cjs && node tests/benchmark/corroboration/pressure.cjs
- DATA: {"cases":13,"executions":22,"reports":38,"uniqueRunValues":23,"lostByOrigin":3,"lostByContent":5,"lostAfter":0,"repeatsAfter":15,"queriesReplayed":68,"rankingsChanged":0}
- ACTION: {"id":"gcztq9hvsa9x","action":"create","statement":"adbcc804d6afdc94e43be1f093a8f5547d9c1dd1e49fff2224cb75f058411d15","created":{"at":"2026-12-18T17:19:48.919Z"},"data":{"command":"node tests/benchmark/corroboration/report.cjs && node tests/benchmark/corroboration/pressure.cjs"}}
- ACTION: {"id":"rqrn1k8ap1cj","action":"edit","statement":"357bd0b6a6473669176ce6b256e2f1c32d3de8a43cb75c844406e06d9badfee2","created":{"at":"2026-12-22T01:04:59.981Z","actor":"akc"},"data":{}}
- ACTION: {"id":"0p2mxpmd7gje","action":"edit","statement":"ee101a9267c175eeba415adcc16d686cee23bd7e9a2e0db5a313ce14d1c03e48","created":{"at":"2026-12-22T01:04:59.995Z","actor":"akc"},"data":{}}

Two reports of one import and reports of two separate imports produced identical stored records. Grouping by origin hid measurements from a shared task and a conflicting account of one run. Connected recall now orders repeated observations after distinct ones with the same priority and matching terms. It keeps all reports available. Only the experimental producer IDs let the grader group copies and flag conflicting values for one execution.

With three slots, the second run surfaced among seven reports. At 1000 reports it fell outside the first 16 candidates. Adding the word "replay" or increasing the record limit recovered it. The broad query took 3.017 ms at p95 across 100 warm calls with the updated ReleaseFast build.

## Applicability

Synthetic SQLite imports, one local requirement and three connected projects. Each of the 13 cases fits within 16 records and 2400 passage bytes. The separate timing test used a three-record limit and warm indexes on macOS arm64.
