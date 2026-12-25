# Shared path and verification details reduced printed tokens on 64 histories

- TYPE: note
- CREATED: 2026-12-17T22:27:54.071Z
- UPDATED: 2026-12-17T22:27:54.071Z
- FILES: src/List.zig, src/memory.zig, tests/benchmark/measure.cjs
- SOURCE: 26tm29kejc0k
- COMMAND: node tests/benchmark/measure.cjs --tokens --reader OUT BEFORE FINAL
- DATA: {"histories":64,"cleanStdoutBefore":12275,"cleanStdoutAfter":8755,"typoStdoutBefore":12270,"typoStdoutAfter":9283,"cleanTotalBefore":23388,"cleanTotalAfter":19959,"typoTotalBefore":23481,"typoTotalAfter":20597,"followUps":0}
- ACTION: {"id":"dnqbr3hhngt6","action":"create","statement":"448bc1a12ed8dffc80551e9605ac38cc4636675b9512d8f7d8ded493da37a0ba","created":{"at":"2026-12-17T22:27:54.071Z"},"data":{"command":"node tests/benchmark/measure.cjs --tokens --reader OUT BEFORE FINAL"}}

Correct answers with exact citations stayed at 36/64 on original questions and rose from 33/64 to 37/64 on misspelled ones. The reader asked for no further searches. Invalid replies counted as failures. Across 12 handpicked queries on this checkout, output fell from 7678 to 7144 tokens. The synthetic notes have more repeated metadata, so their savings can overstate the effect on longer records.

## Applicability

Standard pack with deterministic numeric IDs. Counted actual plain recall output using o200k_base. One gpt-5.4-nano-2026-03-17 answer per history and build with one optional follow-up.
