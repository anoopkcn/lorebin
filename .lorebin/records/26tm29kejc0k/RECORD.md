# Recover misspelled queries and reduce repeated recall output

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-17T22:13:13.593Z
- UPDATED: 2026-12-22T00:46:02.632Z
- FILES: src/memory.zig, src/index.zig
- FILES: tests/benchmark/measure.cjs
- FILES: src/spelling.zig
- FILES: src/List.zig
- PRODUCES: 8f7nw2bfyc40
- ACTION: {"id":"create","action":"create","revision":"09b76eb18b16e3d2a947edf3795a9ad7cc2cbd3af78e91f5ed164bd687f36368","created":{"at":"2026-12-17T22:13:13.593Z"},"data":{}}
- ACTION: {"id":"cwym1g0kynb8","action":"edit","revision":"4cc6d5a1318aecd360cbc1946dcbc708661faebfff67236add2cbe72180e4b02","created":{"at":"2026-12-22T00:46:02.621Z","actor":"akc"},"data":{}}
- PRODUCES: dnqbr3hhngt6
- ACTION: {"id":"n6kfewq8gmz6","action":"edit","revision":"f9fe3dd632e89fbb11e746a311fd09a5c2b341ac5215b7d639e12cd7df1afbd6","created":{"at":"2026-12-22T00:46:02.632Z","actor":"akc"},"data":{}}

## Resolution

Added conservative one-edit correction for text queries and shared repeated output metadata. The unchanged and misspelled packs both reached 52/52 complete results. See 8f7nw2bfyc40 for the first-result tradeoff and dnqbr3hhngt6 for the reader costs.
