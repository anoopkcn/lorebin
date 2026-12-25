# Make long questions and code reviews surface the evidence an agent needs first

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T03:41:18.614Z
- UPDATED: 2026-12-22T01:05:11.821Z
- FILES: src/recall_rank.zig, src/review.zig, skills/lorebin/SKILL.md, tests/benchmark
- PRODUCES: j3rc8f99hk8g
- ACTION: {"id":"6r4dra50he69","action":"create","statement":"ed0e159a546c0a0337db176c7d2b64e20a9f56de2622dc89d58b66ace3bd49ff","created":{"at":"2026-12-18T03:41:18.614Z"},"data":{}}
- ACTION: {"id":"epmzxb1bj9pg","action":"edit","statement":"5bf51b802e9a2b85b7fe1df6d8500056f92b82aeb6eb05737dba149d173bbdf4","created":{"at":"2026-12-22T00:46:02.766Z","actor":"akc"},"data":{}}
- ACTION: {"id":"2vfzktdmv8vw","action":"edit","statement":"e294b228ef331eeecad1276707097152b208113b49c3f41d01393fd393bc37bd","created":{"at":"2026-12-22T00:46:02.779Z","actor":"akc"},"data":{}}
- ACTION: {"id":"3j0rbx3wvxzw","action":"edit","statement":"7992b8180f4b4b06adcec76bc88fe593f35ddcb415438bff3045d35c5bb42bf9","created":{"at":"2026-12-22T01:04:59.940Z","actor":"akc"},"data":{}}
- ACTION: {"id":"1v4b1pzkt0wy","action":"edit","statement":"578c46bf100fd85a3b6a62e342d35ff30b1061cfdaa7286941eca8b3e843a3cf","created":{"at":"2026-12-22T01:04:59.953Z","actor":"akc"},"data":{}}
- ACTION: {"id":"ae7r6znnxe2x","action":"edit","statement":"68c35c687a7ab92fbd3e4ea0de07cce73af29b39e4ec58b670a0f1523bf9de8f","created":{"at":"2026-12-22T01:05:11.821Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-6r4dra50he69","action":"close","statement":"68c35c687a7ab92fbd3e4ea0de07cce73af29b39e4ec58b670a0f1523bf9de8f","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Findings

The old build ranked the SQLite tag-filter finding ninth for the full review prompt. It appeared third when reviewing the edit itself. Recognizing qualified names and comparing changed spans moved it to first for both lookups. A large distractor run caught a regression when a common time unit dominated the term counts. Count records with two or more query terms before weighting unusual words.

All 30 questions and 10 reviews produced the same text and JSON before and after the fixes for repeated names, citations and quoted paths. Keeping only the question put a designated record first in 26 of 28 cases. Adding the entire agent prompt put one first in 10 of 28. Include file paths and identifiers in a lookup and leave out tool rules and response instructions.

## Resolution

Improved recall for coding questions, paths and identifiers. Diff reviews now point to the changed expression and nearby retest guidance. Updated the existing guide. Replayed all 180 Sonnet and Terra sessions, regenerated the report and checked both chart sizes. All seven additional passes came from retrieving measurements. See j3rc8f99hk8g for retrieval and vs078nezhk57 for read-only Git review. The Debug and ReleaseSafe suites and all 40 Node tests passed. Cross-compiled for Windows x64.
