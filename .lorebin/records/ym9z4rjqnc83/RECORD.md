# Word overlap across records removed all 13 unrelated results in the benchmark

- TYPE: note
- CREATED: 2026-12-17T23:06:47.418Z
- UPDATED: 2026-12-17T23:06:47.418Z
- FILES: src/ContextQuery.zig, src/index.zig, src/preview.zig
- SOURCE: nrdx86zy1zsh
- COMMAND: zig build benchmark -- --baseline PREVIOUS_RUN
- DATA: {"unrelated":16,"emptyBefore":9,"emptyAfter":16,"notesBefore":13,"notesAfter":0,"unrelatedTokensBefore":692,"unrelatedTokensAfter":96,"identicalResponses":128,"cleanComplete":52,"typoComplete":52,"partialEmpty":0,"partialGaps":12}
- ACTION: {"id":"ym9z4rjqnc83","action":"create","statement":"32f895170fac116f1d86b8c86658ef4973bdc91bc01f4aa28322e3aff7872d75","created":{"at":"2026-12-17T23:06:47.418Z"},"data":{"command":"zig build benchmark -- --baseline PREVIOUS_RUN"}}

All 128 original and misspelled outputs were identical to the baseline. A separate check paired every question with all 15 other base histories. Of those 240 searches, 97 returned notes before the change and six returned notes afterward. A different history can still share relevant terms, so these pairings are diagnostic.

## Applicability

Standard benchmark with the earlier integrated run on 0419555 as the baseline. Token counts use o200k_base and cover only the 16 unrelated searches.
