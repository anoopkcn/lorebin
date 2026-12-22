# Keep a distinct measurement in connected recall before the candidate cutoff

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T17:38:22.696Z
- UPDATED: 2026-12-22T00:46:02.841Z
- FILES: src/retrieval.zig, tests/benchmark/corroboration
- BASED-ON: gcztq9hvsa9x
- PRODUCES: 876e4h95ncv7
- ACTION: {"id":"create","action":"create","revision":"7c5f908c44f86091ec576982ff1893d5badc16713b182675b186db574cd92202","created":{"at":"2026-12-18T17:38:22.696Z"},"data":{}}
- ACTION: {"id":"19kekfk1f2z8","action":"edit","revision":"28d19c4f769003f0b823e072f489a0f2ee61b275e137666443d74da9e34d934b","created":{"at":"2026-12-22T00:46:02.841Z","actor":"akc"},"data":{}}

Test the three-slot query against 1000 reports. Preserve exact matches, local evidence and coverage counts. Compare ranking and latency with the earlier build.

## Findings

Also validate concurrent retrieval, revision identity, visibility of derived evidence, claim races, retries, expiry and recovery before settling the design.

## Resolution

The CLI now selects distinct observations before the cutoff for connected recall. Verified the three-record result through 10000 reports, exact releases, local behavior and unchanged earlier query rankings. See 876e4h95ncv7.
