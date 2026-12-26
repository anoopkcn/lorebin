# Open traces found complete evidence on 6 of 8 project questions and 0 of 8 broken chains

- TYPE: note
- CREATED: 2026-12-25T23:22:49.927Z
- UPDATED: 2026-12-25T23:22:49.927Z
- DATA: {"open_project_questions":8,"open_project_complete":6,"open_project_extras":12,"intact_given_complete":8,"missing_given_complete":0,"original_rows_unchanged":1630}
- COMMAND: node benchmark/offline/evidence.cjs --out zig-out/evidence.json
- CLAIM: c-z6m2fxtwwhzt
- PRODUCER: v021-cases
- RUN: c-z6m2fxtwwhzt
- EVENT: 889kdwssr0zd
- SOURCE: 4r5jnxjkbmg3@6a15b820baac4124bcf95a266b1a1ae801f276016e7a22432e6dfd494ea423b3
- CHECK: passed
- ACTION: {"id":"889kdwssr0zd","action":"create","statement":"f2374617a9c3b002251a56eec99dd667434599e1940e0e98b38ec72bf7f545e4","created":{"at":"2026-12-25T23:22:49.927Z","actor":"v021-cases"},"data":{"command":"node benchmark/offline/evidence.cjs --out zig-out/evidence.json","producer":"v021-cases","run":"c-z6m2fxtwwhzt","event":"889kdwssr0zd"}}

On branch `v021/cases`, commit `756a7eb534e4ae761dfd6afe92fe70e10369c261` adds fresh trace cases and a runner. The base and project snapshot are `6049d4220e8ca89ac0630edda14c1299751247ab`. The open run used Lorebin 0.20.2, Zig 0.17.1 in ReleaseSafe mode and Node.js 26.15.1.

We got exact evidence for 8 of 8 intact controlled questions with a given start and 7 of 8 from search. Removing one needed link left 0 complete answers in both modes. With both a missing link and a misleading citation the traces added 7 unrelated records with a given start and 6 from search.

The project cases had 6 exact answers and 12 unrelated records in either mode. Both misses concern the rule for silent record mistakes. The pinned evidence differs from the current revision, and the later assessment appears under reasons. The cases measure useful evidence and do not establish dependencies. The reserved set remains unscored for `v021-compare`.

All 36 tests in `node --test benchmark/offline/*.test.cjs` passed. `zig build test` and `node benchmark/offline/run.cjs --only trace,typed` passed. Comparing the original and updated harnesses gave 1,630 identical result rows. Running the new benchmark against the separate baseline and the local build gave 80 identical rows.

