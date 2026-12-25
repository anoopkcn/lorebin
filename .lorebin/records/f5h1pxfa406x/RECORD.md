# A coverage cutoff silenced 5 of 12 new unrelated questions, up from 2

- TYPE: note
- CREATED: 2026-12-22T03:45:19.653Z
- UPDATED: 2026-12-22T03:45:19.653Z
- FILES: src/recall_query.zig, src/index.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"heldAfter":5,"heldBefore":2,"minRecords":32,"openAfter":12,"openBefore":4,"projectCompleteAfter":25,"projectCompleteBefore":25,"questionsPerHalf":12,"threshold":0.25}
- COMMAND: node benchmark/offline/run.cjs --baseline OLDER --only find
- ACTION: {"id":"f5h1pxfa406x","action":"create","statement":"49529472c0fc742f97618fc99c09637ac083023ced7efd75cadcd8669f2bda91","created":{"at":"2026-12-22T03:45:19.653Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --baseline OLDER --only find"}}

Recall used to count matching words across all records together, so in a larger project almost any question passed. It now returns nothing when no single record covers a quarter of the question, with rare and unknown words counting more. Four matching words in one record, a matching code name or a project under 32 records skips the cutoff. Open unrelated questions scored at most 0.18 and real ones at least 0.37. The new questions show that this gap was too optimistic. No project question lost its evidence.
