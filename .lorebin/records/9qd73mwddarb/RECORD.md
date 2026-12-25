# Text recall returned a useful first note in 51 of 52 supported histories

- TYPE: note
- CREATED: 2026-12-17T23:29:55.585Z
- UPDATED: 2026-12-18T00:47:31.750Z
- FILES: src/memory.zig, src/ContextQuery.zig, tests/memory.sh
- SOURCE: 0am97kgvsvkr
- COMMAND: zig build benchmark -- --baseline PREVIOUS_RUN
- DATA: {"supported":52,"firstBefore":37,"firstAfter":51,"typoFirstBefore":37,"typoFirstAfter":51,"complete":52,"typoComplete":52,"mrrBefore":0.846,"mrrAfter":0.99,"unrelatedEmpty":16,"cleanTokens":8755,"typoTokens":9283}
- ACTION: {"id":"9qd73mwddarb","action":"create","statement":"56a4f510aa910d7d95953e817b1ede206d49f24365b094e6cade2089ec8a4f60","created":{"at":"2026-12-17T23:29:55.585Z"},"data":{"command":"zig build benchmark -- --baseline PREVIOUS_RUN"}}

The order changed for 17 histories per spelling. Fourteen gained a useful first result and none lost one. Both builds returned the same set of notes per search. A plain finding with the previous retry limit still ranked above its replacement. All 16 persistence sequences passed. The public questions informed development. The run did not measure model answers. Commit `ee8e7e3` contains the individual rankings in `first-result-2026-12-18.csv`.

## Applicability

Standard offline benchmark comparing builds a39b615c08da and fa0464903347. Each replay allowed three results and 2400 bytes. The o200k_base token counts cover printed output across 64 searches per spelling.
