# A named record appeared in the first three results for 27 of 28 project questions

- TYPE: note
- CREATED: 2026-12-18T04:12:25.990Z
- UPDATED: 2026-12-18T04:12:25.990Z
- FILES: tests/benchmark/project/lookup.json, src/recall_query.zig, src/review.zig
- SOURCE: 6r4dra50he69
- COMMAND: node tests/benchmark/project/lookup.cjs BASE PREVIOUS lookup.json
- DATA: {"questions":28,"beforeFirst":21,"afterFirst":26,"beforeThree":24,"afterThree":27,"diffs":10,"beforeReviewFirst":3,"afterReviewFirst":5,"beforeReviewThree":7,"afterReviewThree":8}
- ACTION: {"id":"j3rc8f99hk8g","action":"create","statement":"0818552aee06cb41ffba28276e95ed3345b0182b312486bd0dc15366d47cbbdb","created":{"at":"2026-12-18T04:12:25.990Z"},"data":{"command":"node tests/benchmark/project/lookup.cjs BASE PREVIOUS lookup.json"}}

Queries were the complete problem descriptions in tests/benchmark/project/cases.cjs. Neither of the two questions with no designated source returned an empty list. A phrase match can still surface incidental text. Check the original passage before drawing a conclusion.

## Applicability

Development comparison on 137 original records from f3bdf13. The checks use designated source IDs and do not grade the passage or the answer. We used the questions to inspect ranking and adjust the implementation.
