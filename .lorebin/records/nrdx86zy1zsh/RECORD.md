# Suppress incidental word matches in engineering recall

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-17T22:59:23.792Z
- UPDATED: 2026-12-17T23:07:03.661Z
- FILES: src/ContextQuery.zig, src/index.zig, tests/memory.sh
- SOURCE: 3g4v01bv4r4v

## Resolution

Longer text queries now require two or three distinct matching stems across eligible records. Short queries, record IDs, file lookups and compound identifiers retain their direct matches. The benchmark flags newly nonempty unrelated searches. See ym9z4rjqnc83 for the retrieval and token measurements.
