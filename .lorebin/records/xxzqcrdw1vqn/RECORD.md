# Measure discovery with agent-written queries on unfamiliar projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T16:56:12.412Z
- UPDATED: 2026-12-18T17:05:23.654Z
- FILES: tests/benchmark
- BASED-ON: hpq25d91fz8m

## Resolution

Ran and audited 36 fresh read-only sessions. All 68 lookups reproduced on fresh stores. See ygj5pzq5495z and tests/benchmark/discovery for the scoring, published queries and controlled replay. All 51 Node tests and 14 Zig build steps passed.
