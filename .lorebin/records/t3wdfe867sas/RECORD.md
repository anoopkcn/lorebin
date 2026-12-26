# 0.21.0 - Warn when search results miss the question

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:30.022Z
- UPDATED: 2026-12-25T23:52:03.844Z
- CHECK: required
- REVIEW: both
- SLUG: v021-warnings
- TAGS: v0.21.0, roadmap
- FILES: src/search/recall_query.zig, benchmark/offline/typed.cjs
- SOURCE: 2rf3qypca95x
- SOURCE: qhq5e57h4tax
- SOURCE: cmg1ybby4tyd
- ACTION: {"id":"t3wdfe867sas","action":"create","statement":"d1a4dab48da62459c74f10ee7fc10778124ad0c2b3d7a36e313a6e0e42108575","created":{"at":"2026-12-25T23:06:30.022Z","actor":"akc"},"data":{}}
- ACTION: {"id":"atg94ahtr4d9","action":"edit","statement":"586c216f314421e786b13f920fc0a0f1d0f8b396df317bbf0a491809a7345b8b","created":{"at":"2026-12-25T23:27:00.393Z","actor":"v021-warnings"},"data":{}}
- ACTION: {"id":"y2bgrkb4kgm1","action":"submit","statement":"586c216f314421e786b13f920fc0a0f1d0f8b396df317bbf0a491809a7345b8b","created":{"at":"2026-12-25T23:27:00.393Z","actor":"v021-warnings"},"data":{"claim":"c-kevpzq9xma2w","commit":"40706f311af4b4a7dbad5ca2b7e15a0dea302b75","check":"24deyn4815hw@f1ab79e358133d9472ec90eef454f1bf77186f04a7497f4941afbdc919f281fc"}}
- ACTION: {"id":"18n1zam47fw6","action":"approve","statement":"586c216f314421e786b13f920fc0a0f1d0f8b396df317bbf0a491809a7345b8b","created":{"at":"2026-12-25T23:27:54.346Z","actor":"akc"},"data":{"submission":"y2bgrkb4kgm1"}}
- ACTION: {"id":"bxs0jgyte197","action":"request_changes","statement":"586c216f314421e786b13f920fc0a0f1d0f8b396df317bbf0a491809a7345b8b","created":{"at":"2026-12-25T23:34:03.357Z","actor":"verify-v021-warnings"},"started":{"at":"2026-12-25T23:34:03.357Z","actor":"verify-v021-warnings"},"completed":{"at":"2026-12-25T23:34:03.357Z","actor":"verify-v021-warnings","outcome":"failed"},"data":{"submission":"y2bgrkb4kgm1","reason":"Review failed in vazn1wvfb8c7. Commit `40706f311af4b4a7dbad5ca2b7e15a0dea302b75` adds a false warning for an exact answer when a single Markdown line break splits a name. In `src/search/recall_query.zig:291`, `mentionsTarget` treats each newline as a sentence boundary.\n\nCreate a project with 51 unrelated facts and one fact titled \"Catalog snapshot\" containing \"Use the nightly export command to save the catalog snapshot as JSON\\nLines.\" Replace `\\n` with a single newline. Run `lorebin recall --local \"Can I export the catalog snapshot as JSON Lines?\"` with and without `--expand`. Both binaries return the same sole record with no unmatched words. Only the candidate warns in text and JSON. Replace the newline with a space and neither warns. Keep the two words together across soft line breaks while preserving real sentence boundaries. Add a regression test for the wrapped answer.\n\n`zig build -Doptimize=ReleaseSafe`, `zig build test` (124/124) and `node --test benchmark/offline/*.test.cjs` (32/32) passed. Against 0.20.2, `node benchmark/offline/warnings.cjs --baseline \"$BASELINE\"` improved detection from 0/6 to 6/6 on the open pairs with 0/6 false warnings in both versions. All 44 comparisons preserved IDs and text and JSON evidence. I left the new reserved pairs unscored.\n\n`node benchmark/offline/run.cjs --only weak,typed --baseline \"$BASELINE\"` improved detection from 7/10 to 9/10 for unanswered Lorebin questions. Existing invented projects stayed at 6/6 open and 1/4 held. False warnings stayed at 5/71 open and 4/49 held. All 220 linked and expanded result lists kept the same ordered IDs. Preserve complete names across Markdown soft line breaks and add a regression test for the wrapped JSON Lines answer in vazn1wvfb8c7.","check":"vazn1wvfb8c7@d1ac94a4a16c25289e17ee6d288a1e5743619883a5be67518b31cf37eb2b9d70"}}
- ACTION: {"id":"xmwy6rc5f1y6","action":"edit","statement":"1b1f450b9bf684f599382d103af6a3e898971f374e532bdc636c90e035308386","created":{"at":"2026-12-25T23:34:03.358Z","actor":"verify-v021-warnings"},"data":{}}
- ACTION: {"id":"4eyxmzk69vpb","action":"edit","statement":"30de53c506c851a3a55e244f0128a36a43883519b785a1e6136b4f6cece783f6","created":{"at":"2026-12-25T23:39:54.981Z","actor":"v021-warnings"},"data":{}}
- ACTION: {"id":"dyat558smtcc","action":"submit","statement":"30de53c506c851a3a55e244f0128a36a43883519b785a1e6136b4f6cece783f6","created":{"at":"2026-12-25T23:39:54.982Z","actor":"v021-warnings"},"data":{"claim":"c-c4bprbjp32cn","commit":"05aa0f2bc02e125e769b9c288298a64ca5163135","check":"hnrtj5sse3v2@1425855e8e80d2136cce58df5bcd5553f834a0beee2468f16316d4d1d9d855f6"}}
- ACTION: {"id":"3p6gqb6w6vnp","action":"approve","statement":"30de53c506c851a3a55e244f0128a36a43883519b785a1e6136b4f6cece783f6","created":{"at":"2026-12-25T23:49:34.179Z","actor":"akc"},"data":{"submission":"dyat558smtcc"}}
- ACTION: {"id":"4a2jxpka82hz","action":"review_passed","statement":"30de53c506c851a3a55e244f0128a36a43883519b785a1e6136b4f6cece783f6","created":{"at":"2026-12-25T23:52:03.844Z","actor":"verify-v021-warnings"},"data":{"claim":"c-kzkh8e6j7snp","result":"completed","commit":"05aa0f2bc02e125e769b9c288298a64ca5163135","check":"2q364h7bvd52@ce789a249eabb318b23c5ee0d674dfd55ce9c04b9e568ddbaf82f1365fc131ea","submission":"dyat558smtcc","message":"Independent review passed. Wrapped names no longer trigger false warnings. The open benchmark detects all six unsupported questions and preserves the evidence. The six new reserved pairs await the combined comparison."}}

## Objective

Warn when the results mention the topic but miss the requested behavior. In 0.20.2, only one of four unanswered questions about the held-out projects triggered a warning or an empty result.

## Acceptance criteria

- Add fresh answerable and unanswerable pairs. Use development examples to change the warning and reserve a separate set for `v021-compare`. Include useful answers with unmatched words.

- Catch more unsupported questions than 0.20.2 without increasing false warnings on useful answers. Report both counts and denominators. A missing word alone is insufficient.

- Keep the warning separate from retrieval. Check that the warning change alone preserves result order, linked evidence and expanded leads in text and JSON.

## Checks

Run `node benchmark/offline/run.cjs --only weak,typed --baseline "$BASELINE"` and `zig build test`. Include a regression test for each side of a pair and report changes in returned IDs separately from warnings.

## Progress

Warn when an option or a named destination is missing from otherwise relevant results. All checks passed. The six new reserved pairs await the combined comparison.

Keep names together across a soft line break without combining evidence from separate sentences, paragraphs or list items. The regression and benchmark checks passed. The six new reserved pairs await the combined comparison.
