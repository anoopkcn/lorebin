# Stopping traces at source links cut extra records from 53 to 6 on held-out questions

- TYPE: note
- CREATED: 2026-12-22T04:53:15.876Z
- UPDATED: 2026-12-22T04:53:15.890Z
- FILES: src/graph.zig, benchmark/offline/trace.cjs
- CONTEXT: lorebin=0.17.0
- DATA: {"heldBelongingAfter":22,"heldBelongingBefore":24,"heldCompleteAfter":9,"heldCompleteBefore":9,"heldQuestions":14,"heldReturnedAfter":28,"heldReturnedBefore":77,"openBelongingAfter":22,"openBelongingBefore":22,"openReturnedAfter":42,"openReturnedBefore":73}
- COMMAND: node benchmark/offline/run.cjs --baseline OLDER --only trace
- ACTION: {"id":"ehwzsqcpjdee","action":"create","statement":"5effa07487d846a8d40ae50ff0b649ea21c2fd157222fad34f1fd1a555d6d708","created":{"at":"2026-12-22T04:53:15.876Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --baseline OLDER --only trace"}}
- REVISITS: 51kb7y7796hn
- ACTION: {"id":"y82ge66j8py4","action":"edit","statement":"395fb2f2cd6c951e1b6007774bbc8428cd2749cf84c8a03e66aaf04943d6be3d","created":{"at":"2026-12-22T04:53:15.890Z","actor":"akc"},"data":{}}

A trace now follows a source link only from the memory it starts at and goes no further. On the open questions every needed memory came through typed links or one source link, while long tails passed through source and continued. The rule was fixed before the held-out questions were scored. Its cost there was two needed memories, both reached before through a source link further along. No question lost a complete answer. Use --relation source with --explain or --impact for the full chain.
