# Keep a distinct measurement in connected recall before the candidate cutoff

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-18T17:38:22.696Z
- UPDATED: 2026-12-18T18:12:49.479Z
- FILES: src/retrieval.zig, tests/benchmark/corroboration
- BASED-ON: gcztq9hvsa9x

Test the three-slot query against 1000 reports. Preserve exact matches, local evidence and coverage counts. Compare ranking and latency with the earlier build.

## Findings

Also validate concurrent retrieval, revision identity, visibility of derived evidence, claim races, retries, expiry and recovery before settling the design.

## Resolution

The CLI now selects distinct observations before the cutoff for connected recall. Verified the three-record result through 10000 reports, exact releases, local behavior and unchanged earlier query rankings. See 876e4h95ncv7.
