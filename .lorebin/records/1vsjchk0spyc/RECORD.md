# Text recall returned all supporting notes in 29 of 29 multi-note histories

- TYPE: note
- CREATED: 2026-12-17T21:59:42.773Z
- UPDATED: 2026-12-22T00:46:02.865Z
- FILES: src/memory.zig, src/ContextQuery.zig, tests/memory.sh
- SOURCE: 0hn50h01agm2
- COMMAND: zig build benchmark
- DATA: {"questions":16,"histories":64,"singleComplete":23,"singleTotal":23,"multiComplete":29,"multiTotal":29,"complete":52,"usefulFirst":37,"gapsEmpty":0,"gaps":12,"statePassed":16,"stateTotal":16}
- REVISITS: bjvdsznjd3v5
- ACTION: {"id":"1vsjchk0spyc","action":"create","statement":"c22ed75f4f92f87e3aab05142f18d8eafe25d91409a545c11cc1e26228714dc8","created":{"at":"2026-12-17T21:59:42.773Z"},"data":{"command":"zig build benchmark"}}
- ACTION: {"id":"0hb5c2ejp3kn","action":"edit","statement":"ac71d9d3c02f73a9e595cc0261bc4b1ed065301ffbfce7cb7d2f07e4218c28a2","created":{"at":"2026-12-22T00:46:02.865Z","actor":"akc"},"data":{}}

The earlier run in bjvdsznjd3v5 missed 15 histories across five questions. The first result stayed fixed while recall promoted matching notes that share distinctive words and cover different query terms. The public questions informed this change. A supporting note with no matching query term can still be missed. Complete retrieval does not guarantee a correct answer.

## Applicability

Standard pack on the working tree after a92ffb5. Four variants per question, five notes per history, one recall with a three-note and 2400-byte limit.
