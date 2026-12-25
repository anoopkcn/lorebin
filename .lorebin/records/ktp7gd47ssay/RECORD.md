# Tracing reasons or effects cut unrelated records from 64 to 4 but missed more project evidence

- TYPE: note
- CREATED: 2026-12-25T13:47:13.892Z
- UPDATED: 2026-12-25T13:47:13.892Z
- FILES: src/search/Trace.zig, benchmark/offline/trace.cjs, benchmark/offline/RESULTS.md
- REVISITS: rqe15vm049cn
- DATA: {"heldQuestions":14,"defaultComplete":7,"focusedComplete":4,"defaultExtras":64,"focusedExtras":4,"inventedQuestions":18,"defaultExact":6,"focusedExact":15}
- CONTEXT: depth=5
- COMMAND: node benchmark/offline/run.cjs --only trace
- ACTION: {"id":"ktp7gd47ssay","action":"create","statement":"fb1c10e5cfa95d36583ba51777ab4b6a3445f982a86ab031112b6ed72503e04e","created":{"at":"2026-12-25T13:47:13.892Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only trace"}}

The benchmark supplied the starting memory and the question type. On 14 held-out project questions the default trace retrieved 19 of 36 needed records and 64 extras. Using `--follow reasons` or `--follow effects` retrieved 15 of 36 and four extras. The new modes also follow `based-on` and `derived-from` citations. General `source` citations still need `--relation source`. Use the default trace to check both directions when completeness matters.

## Evidence

On 18 invented questions with complete links, exact answers rose from 6 to 15. With one needed link removed, both methods found all needed records in 2 of 18 cases. The default trace matched the packaged 0.19.1 record IDs and order in all 156 comparisons. See benchmark/offline/RESULTS.md for the run on the development build based on a78322f.
