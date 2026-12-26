# The handoff checks distinguish retries from duplicate writes

- TYPE: note
- CREATED: 2026-12-25T23:24:07.489Z
- UPDATED: 2026-12-25T23:24:07.489Z
- CLAIM: c-2vcq18jdt757
- PRODUCER: v021-handoff
- RUN: c-2vcq18jdt757
- EVENT: cb6rkeejw2bm
- SOURCE: xbg33wpcq4j9@863a9d34ae74262eec47f2be0a5e673c397411ab91cab9c252af7ba386c7fbeb
- CHECK: passed
- ACTION: {"id":"cb6rkeejw2bm","action":"create","statement":"603e348515ea597cc8dbcdab40f770e76e5561f9158c0fdf4398d5b7045b5864","created":{"at":"2026-12-25T23:24:07.489Z","actor":"v021-handoff"},"data":{"producer":"v021-handoff","run":"c-2vcq18jdt757","event":"cb6rkeejw2bm"}}

Branch `v021/handoff` at `3a6713f1766631caaedc4f524b8abfd1e8336316` builds on `6049d4220e8ca89ac0630edda14c1299751247ab`.

On 0.20.2 the benchmark credited a guessed next step and a completion with two distinct passing reports. The updated runner rejects both. Replaying a lost claim response with the same actor, arguments and request ID recovered the original claim. Changing the key or lease failed the case.

The new submission case drops a passing report receipt while the actor holds two claims. Exact replay and a history lookup each recovered one report. After a refreshed handoff and finish, the target remained open for review and the second claim stayed active. A new key saved two reports and failed the case. The fixture blocked a wrong-target finish and counted it separately from the two successful queue writes.

`zig build`, `node --test benchmark/offline/workflows.test.cjs` (10 of 10), `node --test benchmark/offline/*.test.cjs` (34 of 34), `zig build test --summary all` (31 of 31 steps and 124 of 124 tests) and `git diff --check` passed. The scripted paths exercised all 18 workflow cases. Live agent performance remains unmeasured.
