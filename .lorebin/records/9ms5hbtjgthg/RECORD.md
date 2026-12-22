# Weighing rare words raised complete evidence from 14 to 25 of 36 project questions

- TYPE: note
- CREATED: 2026-12-22T03:35:02.322Z
- UPDATED: 2026-12-22T03:35:02.350Z
- FILES: src/index.zig, src/ContextQuery.zig
- CONTEXT: lorebin=0.17.0
- DATA: {"after":25,"before":14,"bm25":20,"heldAfter":9,"heldBefore":4,"heldBm25":7,"medianMs10000After":13.8,"medianMs10000Before":11.8,"openAfter":16,"openBefore":10,"openBm25":13,"questions":36,"typoAfter":23,"typoBefore":14,"unrelated":12,"unrelatedQuiet":4}
- COMMAND: node benchmark/offline/run.cjs --baseline OLDER
- ACTION: {"id":"create","action":"create","revision":"212cb110a6ad8eee272a6f1b0d6471c3a4bd2a892014943890a9ed8ac54b15a8","created":{"at":"2026-12-22T03:35:02.322Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --baseline OLDER"}}
- REVISITS: qt1ed4vkst76
- ACTION: {"id":"19499gym5dzh","action":"edit","revision":"42d522420f42d19b56c09ed68e6ab34cf5aeb964bea865dbd8d188a5cc48b335","created":{"at":"2026-12-22T03:35:02.350Z","actor":"akc"},"data":{}}

Recall gave every ordinary matching word nearly the same score, so common words in a title outranked a rare word that answered the question. Questions of four or more words with at least 16 matching records now add the SQLite BM25 score to the existing one. Weights from 16 to 64 gave the same result on the 18 open questions, and 20 was chosen before scoring the held-out half. The engineering, Decide, Notice and Check scores did not change. One misspelled question lost its evidence, and one question lost its first place in both wordings. Per-question results of the held-out half were visible once during the first diagnosis but were not used to choose the weight.
