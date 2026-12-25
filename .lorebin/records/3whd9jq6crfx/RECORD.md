# Expanding local recall found complete evidence for 30 of 44 questions without links

- TYPE: note
- CREATED: 2026-12-25T14:12:11.316Z
- UPDATED: 2026-12-25T14:12:11.316Z
- FILES: src/search/leads.zig, src/search/ranking.zig, benchmark/offline/typed.cjs, benchmark/offline/RESULTS.md
- REVISITS: rpjk6xrw1gm3
- DATA: {"heldQuestions":44,"completeExpanded":30,"completeSix":21,"completeThree":18,"gained":10,"lost":1,"extrasExpanded":145,"extrasSix":176}
- CONTEXT: links=removed
- COMMAND: node benchmark/offline/run.cjs --only typed
- ACTION: {"id":"3whd9jq6crfx","action":"create","statement":"078ef0a9994564dddd970ad0e270acc36f54263412cf1d69bd4ea1340500ebca","created":{"at":"2026-12-25T14:12:11.316Z","actor":"akc"},"data":{"command":"node benchmark/offline/run.cjs --only typed"}}

Use `recall --local --expand` to look for evidence when few links are saved. It reuses words from up to three matches. Text leads must share two distinct word stems. They fill only the places left by saved links and appear separately in `.result.leads`. Weak matches skip expansion. Shared words alone do not justify adding a link.

## Evidence

After removing every link from the two held-out invented projects, expanded recall found 69 of 84 needed records. Ordinary six-result recall found 57. Expansion gained ten complete answers and lost one. With links intact ordinary recall found all needed records in 34 of 44 cases. The default matched the packaged 0.19.1 IDs and order on all 110 linked questions. The benchmark scores records retrieved, not the answers an agent would give.
