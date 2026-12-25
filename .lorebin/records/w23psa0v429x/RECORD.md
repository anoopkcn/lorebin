# Direct source citations at the ends of traces recovered four needed project records with two extras

- TYPE: note
- CREATED: 2026-12-25T13:55:44.844Z
- UPDATED: 2026-12-25T13:55:44.844Z
- FILES: src/search/Trace.zig, tests/relations.sh, benchmark/offline/trace.cjs, benchmark/offline/RESULTS.md
- REVISITS: ktp7gd47ssay
- DATA: {"heldQuestions":14,"completeBefore":4,"completeAfter":6,"exactBefore":2,"exactAfter":4,"neededFoundBefore":15,"neededFoundAfter":19,"extrasBefore":4,"extrasAfter":6}
- CONTEXT: depth=5
- COMMAND: node benchmark/offline/run.cjs --only trace
- ACTION: {"id":"w23psa0v429x","action":"create","statement":"8933c5b1b4295fbfd53d0bd04e20714ffb34f8b92cf4185d9c92ac14360f5075","created":{"at":"2026-12-25T13:55:44.844Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only trace"}}

When a branch has no typed link, based-on citation or derived-from citation in the chosen direction, `--follow` now shows direct source citations and stops. A more specific path wins even when it takes more steps. Check the original record before treating a citation as evidence of a dependency. Use `--relation source` for chains.

## Evidence

With the starting memory and question type supplied, the two builds of `--follow` completed 4 and 6 of 14 held-out project questions. The default completed 7 and returned 64 unrelated records. For the 15 invented questions with a needed link replaced by a general citation, complete answers rose from 2 to 7. A wrong citation with a link missing added three unrelated records. The default result IDs and order matched 0.19.1 in all 216 comparisons. See benchmark/offline/RESULTS.md.
