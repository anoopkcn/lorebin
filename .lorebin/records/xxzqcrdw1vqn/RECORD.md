# Measure discovery with agent-written queries on unfamiliar projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T16:56:12.412Z
- UPDATED: 2026-12-22T00:46:02.816Z
- FILES: tests/benchmark
- BASED-ON: hpq25d91fz8m
- PRODUCES: ygj5pzq5495z
- ACTION: {"id":"create","action":"create","revision":"16fe46f23b4ff8cfe035184251502bdef01b24938c7f39acbbcf1b075f2b545c","created":{"at":"2026-12-18T16:56:12.412Z"},"data":{}}
- ACTION: {"id":"g864w9ptsm2r","action":"edit","revision":"f6085c4a13fe43397bf04e37edc60bb863f472a2169c279609f1dd05d32c64aa","created":{"at":"2026-12-22T00:46:02.816Z","actor":"akc"},"data":{}}

## Resolution

Ran and audited 36 fresh read-only sessions. All 68 lookups reproduced on fresh stores. See ygj5pzq5495z and tests/benchmark/discovery for the scoring, published queries and controlled replay. All 51 Node tests and 14 Zig build steps passed.
