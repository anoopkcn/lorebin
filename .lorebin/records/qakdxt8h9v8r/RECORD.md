# Both Lorebin guides completed the same tasks when shell limits were explicit

- TYPE: observation
- CREATED: 2026-12-18T20:33:20.371Z
- UPDATED: 2026-12-18T20:33:20.371Z
- METRIC: sessions=144
- METRIC: matched_pairs=72
- METRIC: tasks=12
- METRIC: node_tests=69
- METRIC: build_steps=16
- ATTEMPT: a-ztmhpdxhcq4y
- PRODUCER: akc
- RUN: a-ztmhpdxhcq4y
- EVENT: qakdxt8h9v8r
- SOURCE: pw6dbs0hbdbd@7976dea7c2352d78fd5fd1becd19bc47012372668690e249e563ee3baeb9253d
- CHECK: passed

The comparison used two full guides on the same CLI at 02ccd88. Terra scored 22/24 with each guide and returned the right facts in both remaining cases with nested fields. Sonnet scored 20/24 with the current guide and 18/24 with the draft. Every miss involved a shell denial. Explaining the existing shell limit yielded 24/24 with each guide. Regrading the private runs reproduced tests/benchmark/skills/results.json byte for byte. All Node tests and zig build test passed.
