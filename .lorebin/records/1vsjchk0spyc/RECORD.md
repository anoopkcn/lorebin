# Text recall returned all supporting notes in 29 of 29 multi-note histories

- TYPE: observation
- CREATED: 2026-12-17T21:59:42.773Z
- UPDATED: 2026-12-17T21:59:42.773Z
- FILES: src/memory.zig, src/ContextQuery.zig, tests/memory.sh
- SOURCE: 0hn50h01agm2
- COMMAND: zig build benchmark
- METRIC: questions=16
- METRIC: histories=64
- METRIC: singleComplete=23
- METRIC: singleTotal=23
- METRIC: multiComplete=29
- METRIC: multiTotal=29
- METRIC: complete=52
- METRIC: usefulFirst=37
- METRIC: gapsEmpty=0
- METRIC: gaps=12
- METRIC: statePassed=16
- METRIC: stateTotal=16

The earlier run in bjvdsznjd3v5 missed 15 histories across five questions. The first result stayed fixed while recall promoted matching notes that share distinctive words and cover different query terms. The public questions informed this change. A supporting note with no matching query term can still be missed. Complete retrieval does not guarantee a correct answer.

## Applicability

Standard pack on the working tree after a92ffb5. Four variants per question, five notes per history, one recall with a three-note and 2400-byte limit.
