# Independent comparison confirms the 0.21.0 selection

- TYPE: note
- CREATED: 2026-12-26T00:09:33.174Z
- UPDATED: 2026-12-26T00:09:33.174Z
- CLAIM: c-zqpa8xj7tana
- PRODUCER: verify-v021-compare
- RUN: c-zqpa8xj7tana
- EVENT: n1d0v4f5sz8f
- SOURCE: 4xn6c7473ebg@ef68542993d77320bb71a9012ed53c2facbbf09bb7cb24c2fac39e72f005959c
- CHECK: passed
- ACTION: {"id":"n1d0v4f5sz8f","action":"create","statement":"a33f44b16b77c7623c4abe5f6d0d73bfdd6b13ca098ddd91ad58522aa3dbeb79","created":{"at":"2026-12-26T00:09:33.174Z","actor":"verify-v021-compare"},"data":{"producer":"verify-v021-compare","run":"c-zqpa8xj7tana","event":"n1d0v4f5sz8f"}}

I reviewed `65a3728...173c5cbfa311030662ee4dd39550dc10921683e0` from a clean detached checkout of the approved `v021/compare` submission. The selected warning and ranking cache code match 0.20.2 at `6049d422`. The benchmark inputs and scoring rules match the frozen comparison. I verified the three saved binary hashes. The local rebuild embeds different checkout paths in the Mach-O symbol table, but all 12 file-backed sections match the selected executable.

`zig build -Doptimize=ReleaseSafe`, all 41 tests in `node --test benchmark/offline/*.test.cjs` and `node benchmark/offline/run.cjs --baseline "$BASELINE"` passed. All 2,320 paired scores and returned ID lists where present matched 0.20.2. I recomputed the six timing rows from the saved runs. At 10,000 records the medians were 11.60 ms for the baseline and 11.69 ms for the selection. Printed sizes matched.

I reran `evidence.cjs` and `warnings.cjs` on both open and held-out sets for the baseline, frozen experiment and selected source. I independently regraded 160 baseline and 480 candidate rows from the expected IDs and verified every table entry. With given starts, optional leads completed 6/8 reserved missing-link questions with five unrelated records. They completed 5/8 reserved project questions with 17 unrelated records. Keep leads optional.

I reproduced the experimental false warning on `f6gdg66tzqje` with and without `--expand`. All three binaries returned the correct skill update command first. Only the experiment warned. The selected build matched the baseline on 68 warning comparisons. Five of six unsupported reserved requests still went undetected. No live trials ran.

