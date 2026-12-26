# Work report

- TYPE: note
- CREATED: 2026-12-26T00:02:02.449Z
- UPDATED: 2026-12-26T00:02:02.449Z
- CLAIM: c-r8jns977t6ek
- PRODUCER: v021-compare
- RUN: c-r8jns977t6ek
- EVENT: zyv8pc3vja7z
- SOURCE: 4xn6c7473ebg@c94c0996f4ed0faba09e24b021032d3bba8ab8d0635dbddd6812ce06707b83d3
- CHECK: passed
- ACTION: {"id":"zyv8pc3vja7z","action":"create","statement":"eeb692cf4ec70e5d7e743586a37426b88401947f76a61e93a9f661d6cbfb37d2","created":{"at":"2026-12-26T00:02:02.449Z","actor":"v021-compare"},"data":{"producer":"v021-compare","run":"c-r8jns977t6ek","event":"zyv8pc3vja7z"}}

On branch `v021/compare`, commit `173c5cbfa311030662ee4dd39550dc10921683e0` documents the selection at `2ffb05db88ac2799a1e3a77f5edc4c30baf25f44`. The comparison base `65a3728b4a92708978f615b544d713e84c7f0618` contains all five reviewed changes. The baseline was 0.20.2 at `6049d422`. Before opening the reserved questions, we froze the scorers and ReleaseSafe binaries with SHA-256 `8b5d3d0f2830bd7655b1e86f63f7a8c3952b821b1600f20432eedb12022cc614` for 0.20.2 and `389e46e3aadf1d591d5cfafc4ec8b7b6ce6f7c4aac15dbbaef2927658135bc48` for the combined build. The selected binary has SHA-256 `351e0c3bea0869158e5d0aaced6d1da9c4c20d5e3ffd22082f96cccf155154d0`.

Both comparisons passed all 41 tests in `node --test benchmark/offline/*.test.cjs` and the standard suite in `node benchmark/offline/run.cjs --baseline "$BASELINE"`. The selected build matched every score and recorded ID list in 2,320 paired results. At 10,000 records the median across six runs was 11.69 ms against 11.60 ms. Output sizes matched.

We ran `node benchmark/offline/evidence.cjs` with `--lorebin "$BASELINE"` and with `--leads` on each candidate. We also ran `node benchmark/offline/warnings.cjs --baseline "$BASELINE"`. Each comparison covered both open and `--held` sets. The selected and combined builds agreed on all 480 evidence rows. Effects traces added one exact open project answer. With a given start, optional leads completed 6/8 reserved missing-link answers with 5 unrelated records. On held-out project history they completed 5/8 with 17 unrelated records. Keep leads optional.

The proposed warning gave a false alarm on the supported skill update in `f6gdg66tzqje`. Excluding it restored the baseline on all 68 comparisons, including zero false warnings among six reserved pairs. Five unsupported requests out of six remain undetected. Reserve fresh questions before further tuning.

The local reviewer can verify the frozen runs under `zig-out/v021-review/compare/` in the main checkout. See `freeze.txt`, `full/results.json`, the open and held JSON files, `diagnose.json`, `cost2` through `cost6`, `trace-cost.json` and the corresponding `selected/` files. No live trials ran.
