# One recall found complete evidence for 23 of 23 single-note cases and 14 of 29 multi-note cases

- TYPE: observation
- CREATED: 2026-12-17T21:24:47.934Z
- UPDATED: 2026-12-17T21:24:55.000Z
- FILES: benchmark/README.md, tests/benchmark/compare.cjs, website/docs/benchmark/trials.csv, website/docs/benchmark/state.json
- COMMAND: zig build benchmark
- METRIC: questions=16
- METRIC: histories=64
- METRIC: supported=52
- METRIC: singleComplete=23
- METRIC: singleTotal=23
- METRIC: multiComplete=14
- METRIC: multiTotal=29
- METRIC: lorebinComplete=37
- METRIC: overlapComplete=34
- METRIC: recentComplete=14
- METRIC: statePassed=16
- METRIC: stateTotal=16

The [saved runs](/website/docs/benchmark/trials.csv) include four versions of each question. Lorebin gained five complete results over word overlap and lost two on collector compatibility. All 15 failures involved joining notes. No method returned an empty list on the 12 insufficient histories. Whether readers would abstain remains untested. All 16 persistence sequences retained the correct visible state through a repeated write, a correction and a deletion.

## Applicability

Standard engineering memory pack at Lorebin 1fede55. Five notes with neutral titles per history, one recall per question, three complete notes and 2400 evidence bytes. No live model or engineering task.
