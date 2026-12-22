# Seven of 16 searches on unrelated histories returned 13 irrelevant notes

- TYPE: note
- CREATED: 2026-12-17T22:57:14.415Z
- UPDATED: 2026-12-22T00:46:02.953Z
- FILES: tests/benchmark/summary.cjs, tests/benchmark/measure.cjs
- SOURCE: g19xhm0xp5mq
- COMMAND: zig build benchmark
- DATA: {"unrelated":16,"emptyUnrelated":9,"irrelevantNotes":13,"partialGaps":12,"emptyPartialGaps":0}
- PROMPTS: nrdx86zy1zsh
- ACTION: {"id":"create","action":"create","revision":"80484012e20ffc822db4498d687344a9f83c17ebcb36ce5bf76f3caa8cc60bc7","created":{"at":"2026-12-17T22:57:14.415Z"},"data":{"command":"zig build benchmark"}}
- ACTION: {"id":"nm7qs2spszhc","action":"edit","revision":"5b6200e392d864069e19ba77eb425710f11dfcb705308b2f299e00a653688ce0","created":{"at":"2026-12-22T00:46:02.953Z","actor":"akc"},"data":{}}

The 12 partial histories all returned notes. They can still be useful even when there is no complete answer. The separate unrelated histories measure searches where no result would have been appropriate.

## Applicability

Standard pack on 0419555 with the integrated benchmark. Each base history gets the preceding family question in pack order.
