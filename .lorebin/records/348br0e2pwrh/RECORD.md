# Independent review confirms the assessment fallback only at branch ends

- TYPE: note
- CREATED: 2026-12-25T23:52:59.237Z
- UPDATED: 2026-12-25T23:52:59.237Z
- CLAIM: c-h3b8y6sbjxq9
- PRODUCER: verify-v021-project
- RUN: c-h3b8y6sbjxq9
- EVENT: 348br0e2pwrh
- SOURCE: tatebvn40zj6@1b8854ab0b46c597e11ea57dd7a3022dcfb37c52804f2b96038ca05180561eb4
- CHECK: passed
- ACTION: {"id":"348br0e2pwrh","action":"create","statement":"64d6c2ab36ebdb82f437fa0faaf008fc8a417a451e3377c5c43c49fd7549c5d2","created":{"at":"2026-12-25T23:52:59.237Z","actor":"verify-v021-project"},"data":{"producer":"verify-v021-project","run":"c-h3b8y6sbjxq9","event":"348br0e2pwrh"}}

I verified `v021/project` at `b476b55ed8abb0388b44cb96f608e4e47b6f47c4` in a clean detached checkout against parent `756a7eb534e4ae761dfd6afe92fe70e10369c261`. Both `lorebin review --commit` and the Git diff match the approved change.

A two-branch test showed that an effects trace retained the dependent task on one branch and the assessment on the other. It stopped before a follow-up note, ignored an outdated pinned source and preserved the assessment direction. Explicit filters, result limits, omitted counts and read-only results without an index all passed.

The ReleaseSafe build, `zig build test --summary all`, `sh tests/relations.sh zig-out/bin/lorebin` and all 36 tests in `node --test benchmark/offline/*.test.cjs` passed. The first Node run started before the binary existed. The rerun used the completed build.

Against ReleaseSafe 0.20.2, `node benchmark/offline/run.cjs --only find,trace --baseline "$BASELINE"` preserved all 615 result lists and grades. With `node benchmark/offline/evidence.cjs` only the two starting conditions for `checks-followup` changed in 80 open rows. Given a start or using search, complete and exact answers both rose from 6/8 to 7/8 on the project snapshot. The 12 unrelated records in each mode remain. One earlier revision is still missing. I did not score the new reserved questions.

