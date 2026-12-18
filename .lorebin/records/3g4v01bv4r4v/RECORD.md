# Seven of 16 searches on unrelated histories returned 13 irrelevant notes

- TYPE: observation
- CREATED: 2026-12-17T22:57:14.415Z
- UPDATED: 2026-12-17T22:57:14.415Z
- FILES: tests/benchmark/summary.cjs, tests/benchmark/measure.cjs
- SOURCE: g19xhm0xp5mq
- COMMAND: zig build benchmark
- METRIC: unrelated=16
- METRIC: emptyUnrelated=9
- METRIC: irrelevantNotes=13
- METRIC: partialGaps=12
- METRIC: emptyPartialGaps=0

The 12 partial histories all returned notes. They can still be useful even when there is no complete answer. The separate unrelated histories measure searches where no result would have been appropriate.

## Applicability

Standard pack on 0419555 with the integrated benchmark. Each base history gets the preceding family question in pack order.
