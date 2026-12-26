# Effects traces find the missing rule assessment in both starting modes

- TYPE: note
- CREATED: 2026-12-25T23:34:49.968Z
- UPDATED: 2026-12-25T23:34:49.968Z
- CLAIM: c-66c4jh5be1wh
- PRODUCER: v021-project
- RUN: c-66c4jh5be1wh
- EVENT: xg7q1cy7vgzz
- SOURCE: tatebvn40zj6@fe0153e1bcd4999154373a9679bc9e5662dfee036fa8fa30167ba687560c5e6b
- CHECK: passed
- ACTION: {"id":"xg7q1cy7vgzz","action":"create","statement":"d4357aefbb4d3354ec2c7fbdaee3fec74cafac80360163fc7418979dc5cd5c74","created":{"at":"2026-12-25T23:34:49.968Z","actor":"v021-project"},"data":{"producer":"v021-project","run":"c-66c4jh5be1wh","event":"xg7q1cy7vgzz"}}

Both starting modes improved from six to seven complete and exact answers on the eight open project questions. Each still returned 12 unrelated records. Only checks-followup changed. No open case lost evidence.

Search found the intended rule, its checks and its rationale for both original misses. Following the same rule directly also missed both. The effects trace now shows the assessment as context where the rule has no dependents and stops at that note. The other question still misses a citation pinned to an earlier revision. All 12 unrelated records came from that question. The new reserved set was not scored and text leads were excluded.

Branch `v021/project` starts at `756a7eb534e4ae761dfd6afe92fe70e10369c261`. The submitted commit is `b476b55ed8abb0388b44cb96f608e4e47b6f47c4`.

- `zig build -Doptimize=ReleaseSafe` and `zig build test --summary all` passed all 31 steps. The first run passed 124 tests. The final rerun reused two cached suites.
- `sh tests/relations.sh zig-out/bin/lorebin` passed with and without the index. The new fixture failed on 0.20.2 as expected.
- `node --test benchmark/offline/*.test.cjs` passed all 36 tests.
- `node benchmark/offline/evidence.cjs` and the same command with `--lorebin "$BASELINE"` compared 80 open rows against ReleaseSafe 0.20.2.
- `node benchmark/offline/run.cjs --only find,trace --baseline "$BASELINE"` returned the same IDs in the same order for 183 search, 216 default trace and 216 focused trace rows.
