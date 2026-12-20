# Connected recall retrieved both required measurements on all six transfer queries

- TYPE: note
- CREATED: 2026-12-18T16:54:27.521Z
- UPDATED: 2026-12-18T16:54:27.521Z
- FILES: tests/benchmark/transfer/recall.cjs, tests/benchmark/transfer/scale.cjs, src/connected_recall.zig
- SOURCE: szndtjtg6zag
- BASED-ON: z429p0tbw5yn
- COMMAND: zig build -Doptimize=ReleaseFast && node tests/benchmark/transfer/recall.cjs && node tests/benchmark/transfer/scale.cjs
- DATA: {"queries":6,"completeAtTwo":6,"records":1000,"samplesPerConfiguration":100,"recallP95ms1":1.905,"recallP95ms10":4.005,"recallP95ms100":20.171,"searchP95ms100":20.165}

The local reading and the same-release sweep ranked first and second on all six queries with either two or four slots. Existing connected search also returned both sources first with four slots. The replay used the original queries without caller-side selection. It did not test how agents formulate queries. Timing covers process startup and warm indexes with no concurrent writes.

## Applicability

Six fixed synthetic queries with a 2400-byte passage budget. Separate timing runs used one selective query, five warmup rounds and 100 CLI calls per mode on macOS arm64 with Zig 0.17.1 ReleaseFast.
