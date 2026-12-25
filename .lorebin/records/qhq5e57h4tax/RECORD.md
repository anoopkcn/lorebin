# Missing names and phrases flagged 37 more unanswered questions and two more useful answers

- TYPE: note
- CREATED: 2026-12-25T14:46:56.944Z
- UPDATED: 2026-12-25T14:47:06.774Z
- FILES: src/search/recall_query.zig, src/search/retrieval.zig, src/search/ranking.zig, benchmark/offline/RESULTS.md
- REVISITS: cmg1ybby4tyd
- DATA: {"heldNearWarned":1,"heldNearTotal":4,"heldNearUnmatched":4,"heldGoodUnmatched":33,"heldFalseWarnings":4,"heldGood":49,"heldDetected":305,"heldUnanswerable":368}
- CONTEXT: limit=3
- COMMAND: node benchmark/offline/run.cjs --only weak,typed
- ACTION: {"id":"qhq5e57h4tax","action":"create","statement":"eab282d585b27d5e8937084326a70f40852e0b7bfce2d90acf789724241c79d4","created":{"at":"2026-12-25T14:46:56.944Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only weak,typed"}}
- ACTION: {"id":"day6sacnnsq3","action":"edit","statement":"7df24d44263e169db1d77d013f0a88b1c0af3b357e63c834e204233a60c86c4b","created":{"at":"2026-12-25T14:47:06.774Z","actor":"akc"},"data":{}}

Keep the decision to expand a search separate from the warning about a missing name or phrase. Skipping expansion on every warning lost one complete answer in each split. Using the original word overlap check for expansion restored both. Missing words alone give too many false warnings to count as detections.

## Evidence

Compared with d1ffc10 at a limit of three, warnings or empty results rose from 268 to 305 of 368 held-out unanswered questions. The new check warned on one of four questions about the held-out projects, up from zero. All four had unmatched terms, as did 33 of 49 useful held-out answers. The benchmark failed because false warnings rose from two to four among those 49 answers. All 110 linked searches and all 110 expanded searches without links returned the same record IDs in the same order as the baseline.
