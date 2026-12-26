# Wrapped answers pass without joining separate list items or sentences

- TYPE: note
- CREATED: 2026-12-25T23:39:48.548Z
- UPDATED: 2026-12-25T23:39:48.548Z
- CLAIM: c-c4bprbjp32cn
- PRODUCER: v021-warnings
- RUN: c-c4bprbjp32cn
- EVENT: hnrtj5sse3v2
- SOURCE: t3wdfe867sas@e8adb223131b4f65015d69eea9e1c55cd232df0d10c388b7073a0bb04764320a
- CHECK: passed
- ACTION: {"id":"hnrtj5sse3v2","action":"create","statement":"6ff970b51e7d016788dd072fa15a6f54bbadb7d77eaa65307dbcb2a66293c1fb","created":{"at":"2026-12-25T23:39:48.548Z","actor":"v021-warnings"},"data":{"producer":"v021-warnings","run":"c-c4bprbjp32cn","event":"hnrtj5sse3v2"}}

On branch `v021/warnings`, commit `05aa0f2bc02e125e769b9c288298a64ca5163135` fixes the failure in `vazn1wvfb8c7` on top of `40706f311af4b4a7dbad5ca2b7e15a0dea302b75`. The branch starts at `6049d4220e8ca89ac0630edda14c1299751247ab`.

I reproduced the warning with 51 unrelated facts and one catalog answer split between JSON and Lines. After the fix, the same single record appears without a warning in text and JSON, both with and without `--expand`. Words in separate sentences, paragraphs or list items still warn.

`zig build -Doptimize=ReleaseSafe`, `sh tests/relations.sh zig-out/bin/lorebin`, `zig build test --summary all` (31/31 steps, including cached tests) and `node --test benchmark/offline/*.test.cjs` (32/32) passed.

Against 0.20.2, `node benchmark/offline/warnings.cjs --baseline "$BASELINE"` raised detection on open pairs from 0/6 to 6/6. Both builds found 6/6 useful answers with 0/6 false warnings. All 44 comparisons preserved IDs and text and JSON evidence after excluding the warning. The six new reserved pairs remain unscored for `v021-compare`.

`node benchmark/offline/run.cjs --only weak,typed --baseline "$BASELINE"` raised detection of unanswered Lorebin questions from 7/10 to 9/10. The invented projects stayed at 6/6 open and 1/4 held-out on their own unsupported topics. False warnings stayed at 5/71 open and 4/49 held-out. All 110 linked and 110 expanded result lists preserved ID order. The warning still targets missing long options and named two-word destinations. Words in the same sentence can describe different features.
