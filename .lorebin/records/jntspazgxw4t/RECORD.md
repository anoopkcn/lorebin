# Integrated context matched local recall on 180 queries and resumed 12 scripted handoffs in one read

- TYPE: note
- CREATED: 2026-12-28T08:47:19.018Z
- UPDATED: 2026-12-28T08:47:19.018Z
- FILES: src/search/context.zig, src/interfaces/cli/context.zig, tests/context.sh, prototype/README.md, prototype/results.json
- REVISITS: ebvz1hqzwsr8
- COMMAND: zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held
- ACTION: {"id":"jntspazgxw4t","action":"create","statement":"56fce04b1973019a512d6287574a71e6a44a8e34fa360281b87bfdf63e869d5a","created":{"at":"2026-12-28T08:47:19.018Z","actor":"akc"},"data":{"command":"zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held"}}

The integrated `lorebin context` command uses the existing checkout, typed graph, rule resolver and verification data. It requires no migration. Use `context TASK --json` for the checkpoint, live claim, decisions, dependencies, effects and issues. An unqualified condition such as `driver=2` also supplies the matching dependency version.

The comparison checked the direct matches, passages, links, weak warnings and unmatched terms against local recall for 120 typed-link questions and 60 questions from the project snapshot, including negative controls. The held-out answers still covered 34 of 44 linked questions and 9 of 18 exact evidence questions. One context read matched the four-read sequence on all 12 scripted continuations with a known task. Median output fell from 5,519 to 1,724 bytes and median read time from 8.82 to 3.56 ms on the Apple M6. These are scripted readers. Live agent behavior remains unmeasured.
