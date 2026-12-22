# Traces found every needed memory in 10 of 10 project questions but returned many extra

- TYPE: note
- CREATED: 2026-12-22T04:14:40.954Z
- UPDATED: 2026-12-22T04:14:40.954Z
- FILES: benchmark/offline/trace.cjs, src/graph.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"bm25TenComplete":3,"inventedComplete":18,"inventedQuestions":18,"missingLinkComplete":2,"projectBelonging":22,"projectComplete":10,"projectExact":5,"projectQuestions":10,"projectReturned":73,"questionOnlyProjectComplete":7,"untypedReturned":104}
- COMMAND: node benchmark/offline/run.cjs --only trace
- ACTION: {"id":"create","action":"create","revision":"e4c38f92900f53d0ea48e204458e730909222be47631951c9e0bf7a2bb6ca10b","created":{"at":"2026-12-22T04:14:40.954Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only trace"}}

Given the starting memory, show --explain, --impact and replacements reached every memory in an answer key that a model reader set from texts without links. Following links without verbs also found them all but returned 104 records instead of 73. Three broad project questions returned 11 to 33 records each. With one needed link missing, Lorebin completed 2 of 18 invented questions, while BM25 with ten records completed 10. Search for the start and then trace completed 7 of 10 project questions.
