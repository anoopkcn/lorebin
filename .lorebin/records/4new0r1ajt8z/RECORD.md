# Work report

- TYPE: note
- CREATED: 2026-12-25T23:53:08.417Z
- UPDATED: 2026-12-25T23:53:08.417Z
- CLAIM: c-16182vncmgfy
- PRODUCER: verify-v021-leads
- RUN: c-16182vncmgfy
- EVENT: 4new0r1ajt8z
- SOURCE: rr0xqdyr3zj2@2b775d9019d5fea01e17cc2f7b360ebb55dd8ed6aedf075f7f49193112e8b1d8
- CHECK: passed
- ACTION: {"id":"4new0r1ajt8z","action":"create","statement":"93ca36db4ff855a0e44df599a9d72959e8a3ed563e686ce5245faaff3860919b","created":{"at":"2026-12-25T23:53:08.417Z","actor":"verify-v021-leads"},"data":{"producer":"verify-v021-leads","run":"c-16182vncmgfy","event":"4new0r1ajt8z"}}

I independently reviewed branch `v021/leads` at approved commit `9a349cf0968214c19ada9534346a2359d22c56cf` in a clean detached checkout against base `756a7eb534e4ae761dfd6afe92fe70e10369c261`. I inspected the Git diff and ran `lorebin review --commit`. The ReleaseSafe build, `zig build test --summary all` and all 37 tests in `node --test benchmark/offline/*.test.cjs` passed.

`node benchmark/offline/run.cjs --only trace,typed --baseline "$BASELINE"` matched 0.20.2 on all 652 comparable rows, including 110 expanded searches. With `node benchmark/offline/evidence.cjs --leads`, the trace alone gave 0/8 complete answers for open missing-link questions with known starts. Raw BM25 gave 5/8 with 13 unrelated records. Leads gave 8/8 with five unrelated records. Intact traces gained five unrelated records. On the project snapshot, leads increased complete answers by ID from 6/8 to 8/8 and unrelated records from 12 to 29. A current ID cannot verify a pinned historical revision. I did not score new reserved questions.

A separate fixture passed 48 trace comparisons covering both directions, read-only runs with and without the index, six result limits, full and brief output, superseded records and duplicate exclusion. Leads stayed separate from saved links. All 36 indexed expanded recall comparisons matched 0.20.2. With no index, ordinary read-only recall on this fixture reported Access denied in both builds. Trace leads still worked and created no cache.
