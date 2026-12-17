# Shared path and verification details reduced printed tokens on 64 histories

- TYPE: observation
- CREATED: 2026-12-17T22:27:54.071Z
- UPDATED: 2026-12-17T22:27:54.071Z
- FILES: src/List.zig, src/memory.zig, tests/benchmark/measure.cjs
- SOURCE: 26tm29kejc0k
- COMMAND: node tests/benchmark/measure.cjs --tokens --reader OUT BEFORE FINAL
- METRIC: histories=64
- METRIC: cleanStdoutBefore=12275
- METRIC: cleanStdoutAfter=8755
- METRIC: typoStdoutBefore=12270
- METRIC: typoStdoutAfter=9283
- METRIC: cleanTotalBefore=23388
- METRIC: cleanTotalAfter=19959
- METRIC: typoTotalBefore=23481
- METRIC: typoTotalAfter=20597
- METRIC: followUps=0

Correct answers with exact citations stayed at 36/64 on original questions and rose from 33/64 to 37/64 on misspelled ones. The reader asked for no further searches. Invalid replies counted as failures. Across 12 handpicked queries on this checkout, output fell from 7678 to 7144 tokens. The synthetic notes have more repeated metadata, so their savings can overstate the effect on longer records.

## Applicability

Standard pack with deterministic numeric IDs. Counted actual plain recall output using o200k_base. One gpt-5.4-nano-2026-03-17 answer per history and build with one optional follow-up.
