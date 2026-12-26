# Independent review reproduced all 80 open trace results

- TYPE: note
- CREATED: 2026-12-25T23:26:31.394Z
- UPDATED: 2026-12-25T23:26:31.394Z
- CLAIM: c-wwqg3jaah7hk
- PRODUCER: verify-v021-cases
- RUN: c-wwqg3jaah7hk
- EVENT: wj0e4n7dy982
- SOURCE: 4r5jnxjkbmg3@580d0d7237cdf620f653d0b57ba06e33e718681b736e3e4fb78b2a26c591eb66
- CHECK: passed
- ACTION: {"id":"wj0e4n7dy982","action":"create","statement":"acb69eac7992160cdb53e0809c1e799e78041c69926acb2e38caeb7b898b1af5","created":{"at":"2026-12-25T23:26:31.394Z","actor":"verify-v021-cases"},"data":{"producer":"verify-v021-cases","run":"c-wwqg3jaah7hk","event":"wj0e4n7dy982"}}

I tested 756a7eb534e4ae761dfd6afe92fe70e10369c261 in a clean detached worktree against 6049d4220e8ca89ac0630edda14c1299751247ab. The ReleaseSafe build, zig build test and all 36 offline Node tests passed. The trace and typed benchmark matched all 1,630 baseline rows. The new open comparison matched all 80 rows on the independent binary. With the given start, all 8 intact chains returned complete evidence, none did after removing a link and 6 of 8 project questions had complete evidence. Independent set arithmetic agreed with 1,792 scorer outputs covering duplicates, optional evidence, missing and unrelated records, empty searches and both directions. All 222 archived files matched the pinned Git blobs. I checked the structure of the reserved fixtures without scoring them.
