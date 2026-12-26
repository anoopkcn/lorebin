# 0.21.0 - Build fresh tests for tracing evidence in project history

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:29.961Z
- UPDATED: 2026-12-25T23:26:38.831Z
- CHECK: required
- REVIEW: both
- SLUG: v021-cases
- TAGS: v0.21.0, roadmap
- FILES: benchmark/cases/trace.json, benchmark/offline/trace.cjs
- SOURCE: 2rf3qypca95x
- SOURCE: w23psa0v429x
- SOURCE: aj5cyjg1hv2n
- ACTION: {"id":"4r5jnxjkbmg3","action":"create","statement":"1e0713a494621578ee2f132b4453d6cc0ab964b970507f544dcd8a55d62d9a55","created":{"at":"2026-12-25T23:06:29.961Z","actor":"akc"},"data":{}}
- ACTION: {"id":"6dcqnzxw2y6p","action":"edit","statement":"d1c150a36dee2433e7fa6d0ae38a5151c74c8ff866ba9d4441cb5b0f042a2669","created":{"at":"2026-12-25T23:22:56.838Z","actor":"v021-cases"},"data":{}}
- ACTION: {"id":"ad3p0yk2h3w5","action":"submit","statement":"d1c150a36dee2433e7fa6d0ae38a5151c74c8ff866ba9d4441cb5b0f042a2669","created":{"at":"2026-12-25T23:22:56.838Z","actor":"v021-cases"},"data":{"claim":"c-z6m2fxtwwhzt","commit":"756a7eb534e4ae761dfd6afe92fe70e10369c261","check":"889kdwssr0zd@116ebae6ae0238d32f321ad9aea1f293267937fd81274808f5af5cedf1ee1ec5"}}
- ACTION: {"id":"89sa2dmdwwx1","action":"approve","statement":"d1c150a36dee2433e7fa6d0ae38a5151c74c8ff866ba9d4441cb5b0f042a2669","created":{"at":"2026-12-25T23:23:31.184Z","actor":"akc"},"data":{"submission":"ad3p0yk2h3w5"}}
- ACTION: {"id":"t8qawfz74jex","action":"review_passed","statement":"d1c150a36dee2433e7fa6d0ae38a5151c74c8ff866ba9d4441cb5b0f042a2669","created":{"at":"2026-12-25T23:26:38.831Z","actor":"verify-v021-cases"},"data":{"claim":"c-wwqg3jaah7hk","result":"completed","commit":"756a7eb534e4ae761dfd6afe92fe70e10369c261","check":"wj0e4n7dy982@2513d8685d732a1a4262c47757972a51082af712ae08bff2c0b8c22baf68da2b","submission":"ad3p0yk2h3w5","message":"The scorer and fixtures passed independent checks. All 80 new open results and 1,630 prior benchmark results matched the baseline. Reserved questions remain unscored."}}

## Objective

Build a repeatable comparison for traces with missing or misleading links. Include questions from real project history and controlled examples where only one link changes.

## Acceptance criteria

- Keep the existing cases intact. Add fresh development and held-out questions with the starting record, direction and required evidence. Mark optional records separately. Reserve the new held-out results for `v021-compare`.

- Compare an intact chain with a missing link, a misleading citation and a same-topic distractor. Cover reasons and effects. Score a known start separately from a start chosen by search.

- Record the 0.20.2 baseline on the development cases. Count complete answers, exact answers and unrelated records. A test must catch both a missing required record and an unrelated addition.

## Checks

Run `node --test benchmark/offline/*.test.cjs` and `node benchmark/offline/run.cjs --only trace,typed` on the existing cases. Document how to repeat the new development set without exposing the reserved answers.

## Progress

Added open and reserved trace cases against a pinned snapshot and controlled changes to links. The 0.20.2 baseline is in benchmark/offline/RESULTS.md. All checks passed. The reserved set remains unscored.
