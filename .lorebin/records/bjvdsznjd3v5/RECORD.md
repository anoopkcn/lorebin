# One recall found complete evidence for 23 of 23 single-note cases and 14 of 29 multi-note cases

- TYPE: note
- CREATED: 2026-12-17T21:24:47.934Z
- UPDATED: 2026-12-18T00:47:31.816Z
- FILES: benchmark/README.md, tests/benchmark/compare.cjs
- COMMAND: zig build benchmark
- DATA: {"questions":16,"histories":64,"supported":52,"singleComplete":23,"singleTotal":23,"multiComplete":14,"multiTotal":29,"lorebinComplete":37,"overlapComplete":34,"recentComplete":14,"statePassed":16,"stateTotal":16}

Commit `a92ffb5` contains the original `trials.csv` and `state.json` files. The runs include four versions of each question. Lorebin gained five complete results over word overlap and lost two on collector compatibility. All 15 failures involved joining notes. No method returned an empty list on the 12 insufficient histories. Whether readers would abstain remains untested. All 16 persistence sequences retained the correct visible state through a repeated write, a correction and a deletion.

## Applicability

Standard engineering memory pack at Lorebin 1fede55. Five notes with neutral titles per history, one recall per question, three complete notes and 2400 evidence bytes. No live model or engineering task.
