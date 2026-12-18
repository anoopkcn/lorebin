# Matching shared names recovered ten more complete engineering searches

- TYPE: observation
- CREATED: 2026-12-18T00:16:04.453Z
- UPDATED: 2026-12-18T00:16:04.453Z
- FILES: src/memory.zig, benchmark/packs/engineering.json
- SOURCE: eg7s1j76z1nj
- COMMAND: node benchmark report tests/benchmark/runs/2026-12-18/previous.json tests/benchmark/runs/2026-12-18/lorebin.json --pack benchmark/packs/engineering.json --gate
- METRIC: supported=39
- METRIC: completeBefore=13
- METRIC: completeAfter=23
- METRIC: firstBefore=13
- METRIC: firstAfter=17
- METRIC: lostPasses=0
- METRIC: largeComplete=23
- METRIC: extraNotes=1000
- METRIC: standardComplete=52
- METRIC: typoComplete=52

Two records that name the same run or policy can cover different parts of a question. Exact evidence rose from 6 to 13 of 26 cases for the first eight questions and from 7 to 10 of 13 for the last four. We inspected only the first eight families when tuning. The standard pack kept 51 useful first results and complete evidence for 52 supported cases. Regional names, indirect build identifiers and recovery times still caused misses.

## Applicability

Engineering pack dd3d74d505e4. Compared d4a0553 with local binary a0aa7e8da141 using three notes per question. The larger run used seed 42.
