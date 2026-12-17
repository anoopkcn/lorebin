# One spelling correction recovered eight incomplete searches on misspelled questions

- TYPE: observation
- CREATED: 2026-12-17T22:27:54.061Z
- UPDATED: 2026-12-17T22:27:54.061Z
- FILES: src/spelling.zig, tests/benchmark/measure.cjs
- SOURCE: 26tm29kejc0k
- COMMAND: node tests/benchmark/measure.cjs --tokens OUT BEFORE SPELLING FINAL
- METRIC: questions=16
- METRIC: histories=64
- METRIC: corrected=60
- METRIC: typoBeforeComplete=44
- METRIC: typoAfterComplete=52
- METRIC: supported=52
- METRIC: firstGained=6
- METRIC: firstLost=3
- METRIC: cleanFirst=37
- METRIC: largeComplete=52

The corrected ranking matched the correctly spelled query in 61 histories. One verb appeared in a different form from the query. In three variants of the export question, a useful note moved out of first place when the original order returned. The first-result gate flagged those losses. Both required notes stayed in the top three. The larger run used 1000 extra notes and seed 42.

## Applicability

Standard pack on 9359c1b and the working tree. Each question had one adjacent transposition and four variants. Three notes and 2400 evidence bytes per search.
