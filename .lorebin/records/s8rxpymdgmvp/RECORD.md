# The guide change passed the unit, shell, Node and TMP checks

- TYPE: note
- CREATED: 2026-12-26T10:21:52.634Z
- UPDATED: 2026-12-26T10:21:52.634Z
- FILES: skills/lorebin/guide.md, tests/skill.sh
- CLAIM: c-wjfzs3ejcnxt
- PRODUCER: akc
- RUN: c-wjfzs3ejcnxt
- EVENT: s8rxpymdgmvp
- CHECK: passed
- SOURCE: rcvvdh4q8c0k@2913d891df987b471cd142b27dd23d60a2d142b322b516a17bceb22369815f05
- ACTION: {"id":"s8rxpymdgmvp","action":"create","statement":"115e3fe464d94d4d770e28bfb1483d65a6233c647cef549c40c459c92bbc81e8","created":{"at":"2026-12-26T10:21:52.634Z","actor":"akc"},"data":{"producer":"akc","run":"c-wjfzs3ejcnxt","event":"s8rxpymdgmvp"}}

On 2026-12-26 commit a5207b2 passed 125 unit tests, 42 offline Node tests and all 19 shell suites on macOS with Zig 0.17.1. The first run failed in `tests/skill.sh` because the two new guide examples were not exercised. The suite now runs both against a connected project and passes.

The TMP check passed 10 of 10 with a patched copy that calls `edit --link`. The pinned copy still calls `link`.

No live agent has run the new `notify` benchmark case, so the effect on agent behavior is unmeasured.
