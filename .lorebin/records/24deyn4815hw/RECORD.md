# Missing options and named destinations exposed two more unanswered project questions

- TYPE: note
- CREATED: 2026-12-25T23:26:51.706Z
- UPDATED: 2026-12-25T23:26:51.706Z
- CLAIM: c-kevpzq9xma2w
- PRODUCER: v021-warnings
- RUN: c-kevpzq9xma2w
- EVENT: 24deyn4815hw
- SOURCE: t3wdfe867sas@64384e05456c9824b220209a8da058a22222886fb4308cd774418e73a5678d33
- CHECK: passed
- ACTION: {"id":"24deyn4815hw","action":"create","statement":"2292fe2baa8d3d6199bdf0a9b88da4b202da349120807642bf02560c255caf42","created":{"at":"2026-12-25T23:26:51.706Z","actor":"v021-warnings"},"data":{"producer":"v021-warnings","run":"c-kevpzq9xma2w","event":"24deyn4815hw"}}

On branch `v021/warnings`, commit `40706f311af4b4a7dbad5ca2b7e15a0dea302b75` follows `6049d4220e8ca89ac0630edda14c1299751247ab`. Both 0.20.2 and the candidate used Zig 0.17.1 and `zig build -Doptimize=ReleaseSafe` on macOS arm64.

The six new development pairs went from 0/6 to 6/6 unsupported questions flagged. Both builds found the expected record on 6/6 supported questions and gave 0/6 false warnings. Across those 12 questions and 10 existing unanswered questions, each run with and without expansion, all 44 comparisons preserved IDs, JSON evidence and text after excluding the warning. Run `node benchmark/offline/warnings.cjs --baseline "$BASELINE"` with the 0.20.2 binary. The six new reserved pairs remain unscored for `v021-compare`. Add `--held` only after freezing that candidate.

The existing benchmark `node benchmark/offline/run.cjs --only weak,typed --baseline "$BASELINE"` found 9/10 unanswered Lorebin questions, up from 7/10. The invented projects stayed at 6/6 open and 1/4 held-out on their own unsupported topics. False warnings stayed at 5/71 open and 4/49 held-out useful answers. Comparing the JSON records found zero changes in ID order across 110 linked and 110 expanded searches. The warning targets missing long options and a named two-word destination at the end of a question. It still misses ordinary unsupported actions such as publishing a webhook. Related words in one sentence can still mask a missing feature.

`zig build test` passed 31/31 steps and 124/124 tests. `node --test benchmark/offline/*.test.cjs` passed 32/32. The shell checks include reversed word order, an exact option alongside a missing one and a useful response with an unmatched word.
