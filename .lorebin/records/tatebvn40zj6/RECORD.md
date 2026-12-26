# 0.21.0 - Find the evidence behind decisions in real project history

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:30.202Z
- UPDATED: 2026-12-25T23:53:05.049Z
- CHECK: required
- REVIEW: both
- SLUG: v021-project
- TAGS: v0.21.0, roadmap
- FILES: src/search/ranking.zig, benchmark/offline/trace.cjs, benchmark/cases/project.json
- SOURCE: 2rf3qypca95x
- SOURCE: w23psa0v429x
- SOURCE: 9ms5hbtjgthg
- SOURCE: j3rc8f99hk8g
- REQUIRES: 4r5jnxjkbmg3
- ACTION: {"id":"tatebvn40zj6","action":"create","statement":"82dcd7686e448c5c0305ab11a9511058121a226c65851fef5a984e0fb0bf8ab0","created":{"at":"2026-12-25T23:06:30.202Z","actor":"akc"},"data":{}}
- ACTION: {"id":"q5j98h3a1s4b","action":"edit","statement":"17cb0ca3b6177d609957b95d3ca2379550124af91eb940cae633b8d7143c2c39","created":{"at":"2026-12-25T23:34:58.650Z","actor":"v021-project"},"data":{}}
- ACTION: {"id":"smm1xbxdg5rt","action":"submit","statement":"17cb0ca3b6177d609957b95d3ca2379550124af91eb940cae633b8d7143c2c39","created":{"at":"2026-12-25T23:34:58.650Z","actor":"v021-project"},"data":{"claim":"c-66c4jh5be1wh","commit":"b476b55ed8abb0388b44cb96f608e4e47b6f47c4","check":"xg7q1cy7vgzz@d26446fecba3bcfc4286b9102addd7d5422b4fde1bcc6c1e69664f1a02502646"}}
- ACTION: {"id":"64p41r5jh6ka","action":"approve","statement":"17cb0ca3b6177d609957b95d3ca2379550124af91eb940cae633b8d7143c2c39","created":{"at":"2026-12-25T23:49:34.233Z","actor":"akc"},"data":{"submission":"smm1xbxdg5rt"}}
- ACTION: {"id":"t8pwycy2ywx2","action":"review_passed","statement":"17cb0ca3b6177d609957b95d3ca2379550124af91eb940cae633b8d7143c2c39","created":{"at":"2026-12-25T23:53:05.048Z","actor":"verify-v021-project"},"data":{"claim":"c-h3b8y6sbjxq9","result":"completed","commit":"b476b55ed8abb0388b44cb96f608e4e47b6f47c4","check":"348br0e2pwrh@1aef73129c820ee755f92d9b7e65d47fd12faedbeba4588872070e07f99c8205","submission":"smm1xbxdg5rt","message":"Independent review passed. Both starting conditions gained one exact project answer and all 615 previous result lists and grades stayed unchanged."}}

## Objective

Find the records that explain a project decision using its saved history. A focused trace with the starting record supplied found all the evidence for 6 of 14 held-out project questions in 0.20.2.

## Acceptance criteria

- Separate misses caused by the starting record, the selected passage and the direction or meaning of a saved link. Use open cases to choose one recurring failure to fix.

- Test a question about a decision and another about what it affects. Include a related but irrelevant record. Keep text-only leads in `v021-leads` separate from this comparison.

- Improve complete answers on the open project cases without increasing unrelated records. Record any cases that lost evidence and preserve a small regression fixture for the chosen failure.

## Checks

Run `node benchmark/offline/run.cjs --only find,trace --baseline "$BASELINE"`, the new development cases and `zig build test`. Report both starting conditions, exact answers and unrelated records.

## Progress

Show assessments as context when an effects trace ends at a rule. The trace stops at the note and preserves link direction. Both starting modes gained one exact project answer without adding unrelated records. A citation pinned to an earlier revision still prevents one complete answer.
