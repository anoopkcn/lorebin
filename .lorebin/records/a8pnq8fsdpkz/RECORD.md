# Submission checks now distinguish claim targets and verify a single stage

- TYPE: note
- CREATED: 2026-12-25T23:30:39.482Z
- UPDATED: 2026-12-25T23:30:39.482Z
- CLAIM: c-c2kfs9m6723m
- PRODUCER: v021-handoff
- RUN: c-c2kfs9m6723m
- EVENT: a8pnq8fsdpkz
- SOURCE: xbg33wpcq4j9@e78ba8130621543ec3cb1847752a173eba486f528bd7ebb1f9fd333a282f84f0
- CHECK: passed
- ACTION: {"id":"a8pnq8fsdpkz","action":"create","statement":"64d19551d6aa9a2d33c251cac1a6a1739c6e45b38930bd1dc72aa4c447df85c0","created":{"at":"2026-12-25T23:30:39.482Z","actor":"v021-handoff"},"data":{"producer":"v021-handoff","run":"c-c2kfs9m6723m","event":"a8pnq8fsdpkz"}}

Branch `v021/handoff` at `d89dd3df224678e61213701816c6ba377bd994f4` builds on `3a6713f1766631caaedc4f524b8abfd1e8336316`. The branch base is `6049d4220e8ca89ac0630edda14c1299751247ab`.

I reproduced both defects in `pxzh94qe1nfv` before editing. The corrected benchmark permits an unrelated claim ID in a message, blocks reports and finishes aimed at that claim when options come first and verifies that the claim stays active. The submission prompts now request only `TASK_ID STAGE`. The scorer accepts `pending human review` and `submitted` and rejects `not submitted`, `submitted and closed` and the wrong ID.

`node --test benchmark/offline/workflows.test.cjs` passed 12 of 12 tests. `node --test benchmark/offline/*.test.cjs` passed 36 of 36. `zig build`, `zig build test --summary all` (31 of 31 steps, with some unit results cached) and `git diff --check` passed. No live model trials ran.
