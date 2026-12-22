# Marking weak matches flagged 260 of 352 held-out questions a project cannot answer

- TYPE: note
- CREATED: 2026-12-22T05:44:53.470Z
- UPDATED: 2026-12-22T05:44:53.490Z
- FILES: src/recall_query.zig, src/retrieval.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"heldFlagged":260,"heldGood":49,"heldGoodFlagged":2,"heldUnanswerable":352,"minOverlap":0.18,"minRecords":32,"openFlagged":131,"openGood":70,"openGoodFlagged":5,"openUnanswerable":198,"ownTopic":10,"ownTopicFlagged":2,"unrelated":24,"unrelatedFlagged":15}
- COMMAND: node benchmark/offline/run.cjs --only weak
- ACTION: {"id":"create","action":"create","revision":"eb779de4af0068f1fa482f5f229aa229255e405259d288a81a4fe56034fb187e","created":{"at":"2026-12-22T05:44:53.470Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only weak"}}
- REVISITS: 1g7yyg9brr7p
- ACTION: {"id":"bg975a34y33n","action":"edit","revision":"310d6784a21703c650518d23b766cd9e6d94f8b9a3b883ca4bdbb7aa55c330fa","created":{"at":"2026-12-22T05:44:53.490Z","actor":"akc"},"data":{}}

Recall compares the distinctive words in a question with each result it shows, and marks the results as weak when none covers 18 percent of them. We chose the threshold on open questions. Counts include empty answers. Adding a list of filler words such as someone and get improved the separation, and combining several signals added little. The mark misses most questions on the project's own topic that no record answers, because those share many words with the records. Search results and their order did not change.
