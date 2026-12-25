# Showing linked memories in recall raised complete answers from 21 to 35 of 44 on held-out projects

- TYPE: note
- CREATED: 2026-12-22T05:31:56.452Z
- UPDATED: 2026-12-22T05:31:56.452Z
- FILES: src/linked.zig, benchmark/offline/typed.cjs
- CONTEXT: lorebin=0.17.0
- DATA: {"heldBm25":22,"heldComplete":35,"heldQuestions":44,"heldWithoutLinks":21,"openBm25":39,"openComplete":51,"openQuestions":66,"openWithoutLinks":37,"projectQuestions":36,"recordLimit":6,"unlinkedProjectComplete":25}
- COMMAND: node benchmark/offline/run.cjs --only typed
- ACTION: {"id":"rpjk6xrw1gm3","action":"create","statement":"4270e5a97a942a07fd6ab50a874e9e664964438c681210ddb5a5b8ad16c24b25","created":{"at":"2026-12-22T05:31:56.452Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only typed"}}

Recall keeps its three best text matches and adds up to three memories reached through links other than source, origin and derived-from. All methods could return six records. Against BM25 it won 13 held-out questions and lost none. Following every link worked as well as choosing verbs from the wording of the question, so recall does not guess. Moving linked memories above text matches gave no reliable gain. Language models wrote the projects, questions and answer keys, and the projects link more fully than this one.
