# 0.21.0 - Recover evidence across missing links in a trace

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-25T23:06:30.141Z
- UPDATED: 2026-12-25T23:53:14.977Z
- CHECK: required
- REVIEW: both
- SLUG: v021-leads
- TAGS: v0.21.0, roadmap
- FILES: src/search/leads.zig, src/search/Trace.zig, tests/relations.sh
- SOURCE: 2rf3qypca95x
- SOURCE: 3whd9jq6crfx
- SOURCE: aj5cyjg1hv2n
- SOURCE: w23psa0v429x
- REQUIRES: 4r5jnxjkbmg3
- ACTION: {"id":"rr0xqdyr3zj2","action":"create","statement":"d5ecdb4f9c6bc59c82f0b1f1e96471de9b5ef153666ee09864ec52e5544bfa20","created":{"at":"2026-12-25T23:06:30.141Z","actor":"akc"},"data":{}}
- ACTION: {"id":"q68rrxebs1h2","action":"edit","statement":"19bbc71a49144db344e704df966d254f4c734bdc7ab85bf88104a51ee63ddd21","created":{"at":"2026-12-25T23:39:39.808Z","actor":"v021-leads"},"data":{}}
- ACTION: {"id":"f2qgt2hk4rg2","action":"submit","statement":"19bbc71a49144db344e704df966d254f4c734bdc7ab85bf88104a51ee63ddd21","created":{"at":"2026-12-25T23:39:39.808Z","actor":"v021-leads"},"data":{"claim":"c-bmmdkx52nhhv","commit":"9a349cf0968214c19ada9534346a2359d22c56cf","check":"rvs2kz0nvbbg@a306e2c56ac4f07151ce79dd23ff613c63057a72fe46b0faf256227ae76af6aa"}}
- ACTION: {"id":"h8mnmk0ayfvy","action":"approve","statement":"19bbc71a49144db344e704df966d254f4c734bdc7ab85bf88104a51ee63ddd21","created":{"at":"2026-12-25T23:49:34.284Z","actor":"akc"},"data":{"submission":"f2qgt2hk4rg2"}}
- ACTION: {"id":"bdyskh8t8m7h","action":"review_passed","statement":"19bbc71a49144db344e704df966d254f4c734bdc7ab85bf88104a51ee63ddd21","created":{"at":"2026-12-25T23:53:14.976Z","actor":"verify-v021-leads"},"data":{"claim":"c-16182vncmgfy","result":"completed","commit":"9a349cf0968214c19ada9534346a2359d22c56cf","check":"4new0r1ajt8z@fb48fce6836016c75380cb2a08c2a500eda41e4f25bd8d7fd6a4ab0012944994","submission":"f2qgt2hk4rg2","message":"Independent review passed. Text leads recovered eight open missing-link answers with five unrelated records. Existing search and trace rows matched 0.20.2. See 4new0r1ajt8z for limitations."}}

## Objective

Let a reader look for evidence beyond a broken chain. On the existing synthetic cases the focused trace found all needed records in 18 of 18 intact cases and 2 of 18 with a link removed.

## Acceptance criteria

- Prototype an opt-in lookup using the question, trace direction and evidence already found. Compare it with the unchanged trace and a simple text search under the same result limit.

- Show why each lead matched. Keep it separate from saved links in text and JSON. Exclude duplicates and never infer approval, a dependency or a replacement from similar words.

- Recover more complete answers on development cases than the focused trace, with fewer unrelated records than adding raw search hits. Preserve the default trace. If the trade-off fails, keep the experiment out of the default CLI and report the measurements.

## Checks

Run `node benchmark/offline/run.cjs --only trace,typed --baseline "$BASELINE"`, the new development cases and `zig build test`. Test missing, misleading and complete links, empty results and read-only use.

## Progress

The opt-in text leads recovered every required ID on the eight open missing-link questions with five unrelated records. Saved links remain separate and the default trace is unchanged. Check revisions before relying on any lead. Report `rvs2kz0nvbbg` contains the checks and trade-offs.
