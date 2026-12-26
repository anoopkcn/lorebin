# 0.21.0 - Compare the combined search changes with 0.20.2

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:30.264Z
- UPDATED: 2026-12-26T00:09:39.767Z
- CHECK: required
- REVIEW: both
- SLUG: v021-compare
- TAGS: v0.21.0, roadmap
- FILES: benchmark/offline/RESULTS.md, benchmark/offline/run.cjs
- SOURCE: 2rf3qypca95x
- SOURCE: xjp8m8nhgr65
- SOURCE: qhq5e57h4tax
- REQUIRES: rr0xqdyr3zj2
- REQUIRES: tatebvn40zj6
- REQUIRES: t3wdfe867sas
- ACTION: {"id":"4xn6c7473ebg","action":"create","statement":"eb9c67747ffff60be01634d556917265908c279801b97b748771481591908b6f","created":{"at":"2026-12-25T23:06:30.264Z","actor":"akc"},"data":{}}
- ACTION: {"id":"dwkz22hjmyfn","action":"edit","statement":"eaf5bd38d7a26f65072c8f4d6ff72cf4fc4196afcad556610b9095602f97ac13","created":{"at":"2026-12-26T00:02:09.335Z","actor":"v021-compare"},"data":{}}
- ACTION: {"id":"yzp64aqyyte2","action":"submit","statement":"eaf5bd38d7a26f65072c8f4d6ff72cf4fc4196afcad556610b9095602f97ac13","created":{"at":"2026-12-26T00:02:09.335Z","actor":"v021-compare"},"data":{"claim":"c-r8jns977t6ek","commit":"173c5cbfa311030662ee4dd39550dc10921683e0","check":"zyv8pc3vja7z@c1a6f2d2dab449c1e94442035a46aa2d4b1fbdb26d3f6fc7ce6d56f41140e00a"}}
- ACTION: {"id":"ykhdna98kepj","action":"approve","statement":"eaf5bd38d7a26f65072c8f4d6ff72cf4fc4196afcad556610b9095602f97ac13","created":{"at":"2026-12-26T00:06:04.669Z","actor":"akc"},"data":{"submission":"yzp64aqyyte2"}}
- ACTION: {"id":"f5k7y03yqfbn","action":"review_passed","statement":"eaf5bd38d7a26f65072c8f4d6ff72cf4fc4196afcad556610b9095602f97ac13","created":{"at":"2026-12-26T00:09:39.766Z","actor":"verify-v021-compare"},"data":{"claim":"c-zqpa8xj7tana","result":"completed","commit":"173c5cbfa311030662ee4dd39550dc10921683e0","check":"n1d0v4f5sz8f@f0af532143db5de799d6d6d9a3b7fb3c512d15e4915bbcd10566211d46a65445","submission":"yzp64aqyyte2","message":"Independent review reproduced the evidence, warning and standard scores. Include the assessment change and optional leads. The warning experiment stays out because it flagged a correct answer."}}

## Objective

Decide which search changes are ready for release. Check the combined behavior against 0.20.2 on the same snapshots and questions.

## Acceptance criteria

- Freeze the candidate and scoring rules before evaluating the new held-out cases. Run both builds with the same inputs and result limits. Compare ordinary recall, focused traces and optional leads separately.

- Report complete answers, exact answers, unrelated records, missed warnings and false warnings by set. Separate project history from synthetic examples. Check latency and output size for regressions.

- Update `benchmark/offline/RESULTS.md` with the commands, revisions, denominators and a recommendation for each change. Investigate every lost case. Return regressions to the relevant task or leave the change out of the release. Reserve fresh cases if tuning resumes.

## Checks

Run `node --test benchmark/offline/*.test.cjs` and `node benchmark/offline/run.cjs --baseline "$BASELINE"`. Run the reserved comparisons from `v021-cases` and `v021-warnings`. Have the reviewer verify the scores against the saved results.

## Progress

Keep assessment context and optional leads. The proposed warning caused a false alarm on a correct skill update, so the selected build keeps the 0.20.2 warnings. The selected build preserved all 2,320 prior scores and all 480 combined evidence rows.
