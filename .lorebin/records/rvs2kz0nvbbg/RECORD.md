# Work report

- TYPE: note
- CREATED: 2026-12-25T23:39:30.110Z
- UPDATED: 2026-12-25T23:39:30.110Z
- CLAIM: c-bmmdkx52nhhv
- PRODUCER: v021-leads
- RUN: c-bmmdkx52nhhv
- EVENT: rvs2kz0nvbbg
- SOURCE: rr0xqdyr3zj2@2d00c483fbfdcea9194747a6461fc5281761ef9a8d5e4514726fecb4327b748c
- CHECK: passed
- ACTION: {"id":"rvs2kz0nvbbg","action":"create","statement":"4e27b9fb48721c16ed58c5a3606a82cb8da01a735de06f6b5d3c378efd3ec1e2","created":{"at":"2026-12-25T23:39:30.110Z","actor":"v021-leads"},"data":{"producer":"v021-leads","run":"c-bmmdkx52nhhv","event":"rvs2kz0nvbbg"}}

Branch `v021/leads` at `9a349cf0968214c19ada9534346a2359d22c56cf` is based on `756a7eb534e4ae761dfd6afe92fe70e10369c261`. The new `--leads QUESTION` option keeps the saved trace unchanged. It uses at most three remaining slots for separately labeled text matches with their source ID and shared words.

`zig build -Doptimize=ReleaseSafe`, `zig build test` and all 37 tests in `node --test benchmark/offline/*.test.cjs` passed. The CLI tests cover missing, complete and misleading links, direction, empty results, limits and read-only use without an index. `node benchmark/offline/run.cjs --only trace,typed --baseline "$BASELINE"` lost no cases against the 0.20.2 ReleaseSafe build at `/Users/akc/develop/lorebin/zig-out/v021-base/bin/lorebin`.

`node benchmark/offline/evidence.cjs --leads` used only the open questions. With a known start and one missing link, the saved trace produced 0 of 8 complete answers. Adding up to three raw BM25 hits gave 5 of 8 with 13 unrelated records. Text leads gave 8 of 8 with 5 unrelated records. With a misleading citation as well, leads gave 8 of 8 with 9 unrelated records versus 7 of 8 with 18 for BM25. With intact links the trace alone gave 8 of 8 and leads added 5 unrelated records.

On the open project snapshot the saved trace gave 6 of 8 with 12 unrelated records. Adding leads gave 8 of 8 by ID with 29 unrelated records. A lead to current text cannot substitute for a pinned revision that has not been verified. We selected the filter on the open questions and did not score the reserved evidence questions.
