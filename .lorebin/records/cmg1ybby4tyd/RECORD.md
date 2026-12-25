# Checking for pairs of distinctive words missed all four unanswered questions about the held-out projects

- TYPE: note
- CREATED: 2026-12-25T14:23:05.154Z
- UPDATED: 2026-12-25T14:23:20.754Z
- FILES: src/search/recall_query.zig, src/search/retrieval.zig, benchmark/cases/project.json, benchmark/offline/RESULTS.md
- REVISITS: 59kq1by7pz1c
- DATA: {"openNearWarned":6,"openNearTotal":6,"heldNearWarned":0,"heldNearTotal":4,"lorebinWarnedOrEmpty":3,"lorebinTotal":10,"heldFalseWarnings":2,"heldGood":49}
- CONTEXT: limit=3
- COMMAND: node benchmark/offline/run.cjs --only weak,typed
- ACTION: {"id":"cmg1ybby4tyd","action":"create","statement":"c0e04485406026c93fec9a9f2616d6c386eb1847957a656882011a1e2aac2fac","created":{"at":"2026-12-25T14:23:05.154Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only weak,typed"}}
- ACTION: {"id":"9ydcqx8tg5zx","action":"edit","statement":"1eed595bcfc568bd7ca85600f98c931a5f0daafe90fa8aae402600be03df3661","created":{"at":"2026-12-25T14:23:20.754Z","actor":"akc"},"data":{}}

When the project contains fewer than three of the distinctive words in a question with at least three, recall looks for two in the same record. This check supplements the weighted overlap threshold. It leaves the matches in place. A weak result skips text expansion.

## Evidence

On the open invented projects the check flagged six unanswered questions on their own topics, up from two. Both builds missed all four on the held-out projects. On ten additional questions about Lorebin both builds warned once and returned nothing twice. A question about syncing tasks with Trello matched records about syncing the search index. The test added no false warnings among 120 answers with a needed record. The original and expanded searches each kept the same IDs in the same order across 110 questions.
