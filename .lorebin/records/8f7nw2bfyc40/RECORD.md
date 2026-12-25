# One spelling correction recovered eight incomplete searches on misspelled questions

- TYPE: note
- CREATED: 2026-12-17T22:27:54.061Z
- UPDATED: 2026-12-17T22:27:54.061Z
- FILES: src/spelling.zig, tests/benchmark/measure.cjs
- SOURCE: 26tm29kejc0k
- COMMAND: node tests/benchmark/measure.cjs --tokens OUT BEFORE SPELLING FINAL
- DATA: {"questions":16,"histories":64,"corrected":60,"typoBeforeComplete":44,"typoAfterComplete":52,"supported":52,"firstGained":6,"firstLost":3,"cleanFirst":37,"largeComplete":52}
- ACTION: {"id":"8f7nw2bfyc40","action":"create","statement":"78ffae92a88156c520de86c1cb1736eea43bc88d13df9184fd816733ce1addd6","created":{"at":"2026-12-17T22:27:54.061Z"},"data":{"command":"node tests/benchmark/measure.cjs --tokens OUT BEFORE SPELLING FINAL"}}

The corrected ranking matched the correctly spelled query in 61 histories. One verb appeared in a different form from the query. In three variants of the export question, a useful note moved out of first place when the original order returned. The first-result gate flagged those losses. Both required notes stayed in the top three. The larger run used 1000 extra notes and seed 42.

## Applicability

Standard pack on 9359c1b and the working tree. Each question had one adjacent transposition and four variants. Three notes and 2400 evidence bytes per search.
