# Connected recall retrieved both required measurements on all six transfer queries

- TYPE: note
- CREATED: 2026-12-18T16:54:27.521Z
- UPDATED: 2026-12-22T01:05:00.009Z
- FILES: tests/benchmark/transfer/recall.cjs, tests/benchmark/transfer/scale.cjs, src/connected_recall.zig
- SOURCE: szndtjtg6zag
- COMMAND: zig build -Doptimize=ReleaseFast && node tests/benchmark/transfer/recall.cjs && node tests/benchmark/transfer/scale.cjs
- DATA: {"queries":6,"completeAtTwo":6,"records":1000,"samplesPerConfiguration":100,"recallP95ms1":1.905,"recallP95ms10":4.005,"recallP95ms100":20.171,"searchP95ms100":20.165}
- ACTION: {"id":"hpq25d91fz8m","action":"create","statement":"b234f34e7a50161d5e0f768216a8f690e7f7fc8ecc1e0351358c774acc7fb717","created":{"at":"2026-12-18T16:54:27.521Z"},"data":{"command":"zig build -Doptimize=ReleaseFast && node tests/benchmark/transfer/recall.cjs && node tests/benchmark/transfer/scale.cjs"}}
- ACTION: {"id":"nxqh6gg0rzkq","action":"edit","statement":"9275c6594f7ef32c2b0fcbda40b5084cc621c63d8cc93c3f3d824136cff94f00","created":{"at":"2026-12-22T01:05:00.009Z","actor":"akc"},"data":{}}

The local reading and the same-release sweep ranked first and second on all six queries with either two or four slots. Existing connected search also returned both sources first with four slots. The replay used the original queries without caller-side selection. It did not test how agents formulate queries. Timing covers process startup and warm indexes with no concurrent writes.

## Applicability

Six fixed synthetic queries with a 2400-byte passage budget. Separate timing runs used one selective query, five warmup rounds and 100 CLI calls per mode on macOS arm64 with Zig 0.17.1 ReleaseFast.
