# Make long questions and code reviews surface the evidence an agent needs first

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T03:41:18.614Z
- UPDATED: 2026-12-22T00:46:02.779Z
- FILES: src/recall_rank.zig, src/review.zig, skills/lorebin/SKILL.md, tests/benchmark
- SOURCE: w9xky4jc9r7w
- PRODUCES: j3rc8f99hk8g
- ACTION: {"id":"create","action":"create","revision":"ed0e159a546c0a0337db176c7d2b64e20a9f56de2622dc89d58b66ace3bd49ff","created":{"at":"2026-12-18T03:41:18.614Z"},"data":{}}
- ACTION: {"id":"epmzxb1bj9pg","action":"edit","revision":"6137822933b08bab1833817859056b173a1a0e97b0dcb898092b6902d7b9dd6b","created":{"at":"2026-12-22T00:46:02.766Z","actor":"akc"},"data":{}}
- PRODUCES: j9evw4t8axw5
- ACTION: {"id":"2vfzktdmv8vw","action":"edit","revision":"ce87ceb77705b62586521aa46ca7a13237f7ef53a8c3050ea9154809a91b6abf","created":{"at":"2026-12-22T00:46:02.779Z","actor":"akc"},"data":{}}

## Findings

The old build ranked the SQLite tag-filter finding ninth for the full review prompt. It appeared third when reviewing the edit itself. Recognizing qualified names and comparing changed spans moved it to first for both lookups. A large distractor run caught a regression when a common time unit dominated the term counts. Count records with two or more query terms before weighting unusual words.

All 30 questions and 10 reviews produced the same text and JSON before and after the fixes for repeated names, citations and quoted paths. Keeping only the question put a designated record first in 26 of 28 cases. Adding the entire agent prompt put one first in 10 of 28. Include file paths and identifiers in a lookup and leave out tool rules and response instructions.

## Resolution

Improved recall for coding questions, paths and identifiers. Diff reviews now point to the changed expression and nearby retest guidance. Updated the existing guide. Replayed all 180 Sonnet and Terra sessions, regenerated the report and checked both chart sizes. All seven additional passes came from retrieving measurements. See j3rc8f99hk8g for retrieval, vs078nezhk57 for read-only Git review and j9evw4t8axw5 for the comparison. The Debug and ReleaseSafe suites and all 40 Node tests passed. Cross-compiled for Windows x64.
