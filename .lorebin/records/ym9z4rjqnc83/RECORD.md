# Word overlap across records removed all 13 unrelated results in the benchmark

- TYPE: observation
- CREATED: 2026-12-17T23:06:47.418Z
- UPDATED: 2026-12-17T23:06:47.418Z
- FILES: src/ContextQuery.zig, src/index.zig, src/preview.zig
- SOURCE: nrdx86zy1zsh
- COMMAND: zig build benchmark -- --baseline PREVIOUS_RUN
- METRIC: unrelated=16
- METRIC: emptyBefore=9
- METRIC: emptyAfter=16
- METRIC: notesBefore=13
- METRIC: notesAfter=0
- METRIC: unrelatedTokensBefore=692
- METRIC: unrelatedTokensAfter=96
- METRIC: identicalResponses=128
- METRIC: cleanComplete=52
- METRIC: typoComplete=52
- METRIC: partialEmpty=0
- METRIC: partialGaps=12

All 128 original and misspelled outputs were identical to the baseline. A separate check paired every question with all 15 other base histories. Of those 240 searches, 97 returned notes before the change and six returned notes afterward. A different history can still share relevant terms, so these pairings are diagnostic.

## Applicability

Standard benchmark with the earlier integrated run on 0419555 as the baseline. Token counts use o200k_base and cover only the 16 unrelated searches.
