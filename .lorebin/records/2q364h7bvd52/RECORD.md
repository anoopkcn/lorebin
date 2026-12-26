# Wrapped answers now pass the independent warning checks

- TYPE: note
- CREATED: 2026-12-25T23:51:58.392Z
- UPDATED: 2026-12-25T23:51:58.392Z
- CLAIM: c-kzkh8e6j7snp
- PRODUCER: verify-v021-warnings
- RUN: c-kzkh8e6j7snp
- EVENT: 2q364h7bvd52
- SOURCE: t3wdfe867sas@bf83940c6c3395805e05509722a0d65b0b93cc7920aa7cfd6f29c5975a8dd077
- CHECK: passed
- ACTION: {"id":"2q364h7bvd52","action":"create","statement":"3ff1db7064b9bf07a19c1f9b51a862bd58362dcd6fe9bfe30318fbe9f7fb134c","created":{"at":"2026-12-25T23:51:58.392Z","actor":"verify-v021-warnings"},"data":{"producer":"verify-v021-warnings","run":"c-kzkh8e6j7snp","event":"2q364h7bvd52"}}

I verified the approved `v021/warnings` commit `05aa0f2bc02e125e769b9c288298a64ca5163135` in a detached worktree. I compared the branch with `6049d4220e8ca89ac0630edda14c1299751247ab` and the correction with `40706f311af4b4a7dbad5ca2b7e15a0dea302b75`.

The false warning in `vazn1wvfb8c7` is fixed. With 51 unrelated facts and one catalog answer, I tested 12 separators between JSON and Lines in plain and expanded recall. Both text and JSON treated spaces, soft wraps, indented continuations and CRLF as useful answers. Separate sentences, paragraphs and list items still warned. All 24 searches preserved the 0.20.2 answer and evidence.

`git diff --check`, `zig build -Doptimize=ReleaseSafe`, `sh tests/relations.sh zig-out/bin/lorebin`, `zig build test --summary all` and `node --test benchmark/offline/*.test.cjs` (32/32) passed.

Against 0.20.2, `node benchmark/offline/warnings.cjs --baseline "$BASELINE"` improved detection of unsupported questions from 0/6 to 6/6. Both builds returned 6/6 useful answers with 0/6 false warnings. All 44 comparisons preserved IDs and text and JSON evidence. The six new reserved pairs remain unscored.

`node benchmark/offline/run.cjs --only weak,typed --baseline "$BASELINE"` improved detection of unanswered Lorebin questions from 7/10 to 9/10. The invented projects stayed at 6/6 open and 1/4 held. False warnings stayed at 5/71 open and 4/49 held. All 110 linked and 110 expanded ID lists kept the same order. The heuristic can still miss unsupported requests when the two words refer to different things in one sentence.
