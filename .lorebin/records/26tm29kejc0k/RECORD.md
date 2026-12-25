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
- ACTION: {"id":"26tm29kejc0k","action":"create","statement":"09b76eb18b16e3d2a947edf3795a9ad7cc2cbd3af78e91f5ed164bd687f36368","created":{"at":"2026-12-17T22:13:13.593Z"},"data":{}}
- ACTION: {"id":"cwym1g0kynb8","action":"edit","statement":"ca3fb1871644342d10221a81bf97910474d13180669c85027e417e94ec74337a","created":{"at":"2026-12-22T00:46:02.621Z","actor":"akc"},"data":{}}
- PRODUCES: dnqbr3hhngt6
- ACTION: {"id":"n6kfewq8gmz6","action":"edit","statement":"a0153f8e5b67976ea8119a81cded1e6ebd13662157609c8bc287ce08cc6d7729","created":{"at":"2026-12-22T00:46:02.632Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-26tm29kejc0k","action":"close","statement":"a0153f8e5b67976ea8119a81cded1e6ebd13662157609c8bc287ce08cc6d7729","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Added conservative one-edit correction for text queries and shared repeated output metadata. The unchanged and misspelled packs both reached 52/52 complete results. See 8f7nw2bfyc40 for the first-result tradeoff and dnqbr3hhngt6 for the reader costs.
