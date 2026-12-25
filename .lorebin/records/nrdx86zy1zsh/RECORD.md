# Suppress incidental word matches in engineering recall

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-17T22:59:23.792Z
- UPDATED: 2026-12-22T01:05:00.046Z
- FILES: src/ContextQuery.zig, src/index.zig, tests/memory.sh
- PRODUCES: ym9z4rjqnc83
- ACTION: {"id":"nrdx86zy1zsh","action":"create","statement":"9e02ea31cb503e7ddc50a454798046fbc8f9221309ad483c97e0db33f0ab9972","created":{"at":"2026-12-17T22:59:23.792Z"},"data":{}}
- ACTION: {"id":"tatfkt6p3q8g","action":"edit","statement":"dc1ac35bef2eba388eb19f85fcc3eb75c2e0e81987be0201a9fcaebbed98dbfe","created":{"at":"2026-12-22T00:46:02.656Z","actor":"akc"},"data":{}}
- ACTION: {"id":"txsbvrxeqrx7","action":"edit","statement":"075fb78eeabb68579e418701213f3a9859aed31c533dcb0e177d35438e3258e0","created":{"at":"2026-12-22T01:05:00.046Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-nrdx86zy1zsh","action":"close","statement":"075fb78eeabb68579e418701213f3a9859aed31c533dcb0e177d35438e3258e0","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Longer text queries now require two or three distinct matching stems across eligible records. Short queries, record IDs, file lookups and compound identifiers retain their direct matches. The benchmark flags newly nonempty unrelated searches. See ym9z4rjqnc83 for the retrieval and token measurements.
