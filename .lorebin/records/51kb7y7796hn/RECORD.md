# Traces found every needed memory in 10 of 10 project questions but returned many extra

- TYPE: note
- CREATED: 2026-12-22T04:14:40.954Z
- UPDATED: 2026-12-22T04:14:40.954Z
- FILES: benchmark/offline/trace.cjs, src/graph.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"bm25TenComplete":3,"inventedComplete":18,"inventedQuestions":18,"missingLinkComplete":2,"projectBelonging":22,"projectComplete":10,"projectExact":5,"projectQuestions":10,"projectReturned":73,"questionOnlyProjectComplete":7,"untypedReturned":104}
- COMMAND: node benchmark/offline/run.cjs --only trace
- ACTION: {"id":"51kb7y7796hn","action":"create","statement":"b45f28dc3cd2ea62408807c02abbab87b9d90a6a4c3458dea90a2a41a4690003","created":{"at":"2026-12-22T04:14:40.954Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only trace"}}

Given the starting memory, show --explain, --impact and replacements reached every memory in an answer key that a model reader set from texts without links. Following links without verbs also found them all but returned 104 records instead of 73. Three broad project questions returned 11 to 33 records each. With one needed link missing, Lorebin completed 2 of 18 invented questions, while BM25 with ten records completed 10. Search for the start and then trace completed 7 of 10 project questions.
