# Suppress incidental word matches in engineering recall

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-17T22:59:23.792Z
- UPDATED: 2026-12-22T01:05:00.046Z
- FILES: src/ContextQuery.zig, src/index.zig, tests/memory.sh
- PRODUCES: ym9z4rjqnc83
- ACTION: {"id":"create","action":"create","revision":"9e02ea31cb503e7ddc50a454798046fbc8f9221309ad483c97e0db33f0ab9972","created":{"at":"2026-12-17T22:59:23.792Z"},"data":{}}
- ACTION: {"id":"tatfkt6p3q8g","action":"edit","revision":"0e38aaeaf9aa5905dd4085a587069ab3e13eb25133a24478e4e67508d51a60fe","created":{"at":"2026-12-22T00:46:02.656Z","actor":"akc"},"data":{}}
- ACTION: {"id":"txsbvrxeqrx7","action":"edit","revision":"dc02f4abe87520a755d99e0f3bedefc9b452d53da54ec973d5c8e88efd42cde3","created":{"at":"2026-12-22T01:05:00.046Z","actor":"akc"},"data":{}}

## Resolution

Longer text queries now require two or three distinct matching stems across eligible records. Short queries, record IDs, file lookups and compound identifiers retain their direct matches. The benchmark flags newly nonempty unrelated searches. See ym9z4rjqnc83 for the retrieval and token measurements.
