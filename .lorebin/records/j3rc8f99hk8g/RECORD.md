# A named record appeared in the first three results for 27 of 28 project questions

- TYPE: observation
- CREATED: 2026-12-18T04:12:25.990Z
- UPDATED: 2026-12-18T04:12:25.990Z
- FILES: tests/benchmark/project/lookup.json, src/recall_query.zig, src/review.zig
- SOURCE: 6r4dra50he69
- COMMAND: node tests/benchmark/project/lookup.cjs BASE PREVIOUS lookup.json
- METRIC: questions=28
- METRIC: beforeFirst=21
- METRIC: afterFirst=26
- METRIC: beforeThree=24
- METRIC: afterThree=27
- METRIC: diffs=10
- METRIC: beforeReviewFirst=3
- METRIC: afterReviewFirst=5
- METRIC: beforeReviewThree=7
- METRIC: afterReviewThree=8

Queries were the complete problem descriptions in tests/benchmark/project/cases.cjs. Neither of the two questions with no designated source returned an empty list. A phrase match can still surface incidental text. Check the original passage before drawing a conclusion.

## Applicability

Development comparison on 137 original records from f3bdf13. The checks use designated source IDs and do not grade the passage or the answer. We used the questions to inspect ranking and adjust the implementation.
