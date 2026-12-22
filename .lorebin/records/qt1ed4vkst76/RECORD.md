# BM25 found complete evidence for 20 of 36 project questions and Lorebin for 14

- TYPE: note
- CREATED: 2026-12-22T03:14:03.873Z
- UPDATED: 2026-12-22T03:14:03.873Z
- FILES: benchmark/cases/project.json, src/recall_rank.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"bm25Complete":20,"bm25RightRecord":24,"engineering":39,"engineeringBm25":5,"engineeringLorebin":39,"heldBm25":7,"heldLorebin":4,"lorebinComplete":14,"lorebinRightRecord":17,"onlyBm25":7,"onlyLorebin":1,"questions":36,"unrelated":12,"unrelatedQuiet":4}
- COMMAND: node benchmark/offline/run.cjs
- ACTION: {"id":"create","action":"create","revision":"3482249166349f20e13f8527d66f7d40c1a6ed8a994033dcd37b6f892894ba31","created":{"at":"2026-12-22T03:14:03.873Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs"}}

Most misses came from ranking other records first, not from choosing the wrong passage in the right record. Lorebin still found all 39 answerable engineering histories, but earlier versions were tuned on that pack. Lorebin also returned results for 8 of 12 unrelated questions. The 36 questions were written before any search ran, by one author, on records sampled with a fixed seed. The gap of 7 cases to 1 is suggestive and could still be chance.
