# Make long questions and code reviews surface the evidence an agent needs first

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-18T03:41:18.614Z
- UPDATED: 2026-12-18T05:01:02.256Z
- FILES: src/recall_rank.zig, src/review.zig, skills/lorebin/SKILL.md, tests/benchmark
- SOURCE: w9xky4jc9r7w

## Findings

The old build ranked the SQLite tag-filter finding ninth for the full review prompt. It appeared third when reviewing the edit itself. Recognizing qualified names and comparing changed spans moved it to first for both lookups. A large distractor run caught a regression when a common time unit dominated the term counts. Count records with two or more query terms before weighting unusual words.

All 30 questions and 10 reviews produced the same text and JSON before and after the fixes for repeated names, citations and quoted paths. Keeping only the question put a designated record first in 26 of 28 cases. Adding the entire agent prompt put one first in 10 of 28. Include file paths and identifiers in a lookup and leave out tool rules and response instructions.

## Resolution

Improved recall for coding questions, paths and identifiers. Diff reviews now point to the changed expression and nearby retest guidance. Updated the existing guide. Replayed all 180 Sonnet and Terra sessions, regenerated the report and checked both chart sizes. All seven additional passes came from retrieving measurements. See j3rc8f99hk8g for retrieval, vs078nezhk57 for read-only Git review and j9evw4t8axw5 for the comparison. The Debug and ReleaseSafe suites and all 40 Node tests passed. Cross-compiled for Windows x64.
