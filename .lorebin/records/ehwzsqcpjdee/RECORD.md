# Stopping traces at source links cut extra records from 53 to 6 on held-out questions

- TYPE: note
- CREATED: 2026-12-22T04:53:15.876Z
- UPDATED: 2026-12-22T04:53:15.890Z
- FILES: src/graph.zig, benchmark/offline/trace.cjs
- CONTEXT: lorebin=0.17.0
- DATA: {"heldBelongingAfter":22,"heldBelongingBefore":24,"heldCompleteAfter":9,"heldCompleteBefore":9,"heldQuestions":14,"heldReturnedAfter":28,"heldReturnedBefore":77,"openBelongingAfter":22,"openBelongingBefore":22,"openReturnedAfter":42,"openReturnedBefore":73}
- COMMAND: node benchmark/offline/run.cjs --baseline OLDER --only trace
- ACTION: {"id":"create","action":"create","revision":"6e586dd1204a518dc9cb0abc2f96746b3061d224be52a7954e8f9c58080f61fe","created":{"at":"2026-12-22T04:53:15.876Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --baseline OLDER --only trace"}}
- REVISITS: 51kb7y7796hn
- ACTION: {"id":"y82ge66j8py4","action":"edit","revision":"61e4ec13032eee38e550f830afc10d7de9f55b28d433b6e869cf5e67582ab935","created":{"at":"2026-12-22T04:53:15.890Z","actor":"akc"},"data":{}}

A trace now follows a source link only from the memory it starts at and goes no further. On the open questions every needed memory came through typed links or one source link, while long tails passed through source and continued. The rule was fixed before the held-out questions were scored. Its cost there was two needed memories, both reached before through a source link further along. No question lost a complete answer. Use --relation source with --explain or --impact for the full chain.
