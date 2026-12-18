# Verify the standalone and shared Lorebin workflows

- TYPE: observation
- CREATED: 2026-12-18T19:32:24.287Z
- UPDATED: 2026-12-18T19:32:24.287Z
- METRIC: zig_tests=53
- METRIC: cli_suites=10
- METRIC: node_tests=65
- ATTEMPT: a-fv24q81raryt
- PRODUCER: akc
- RUN: a-fv24q81raryt
- EVENT: xjp3apwbamqh
- SOURCE: jzn7581t6yg4@05aae17af1d8dfa9deb6a043eb0fbb9752568c6458f439fb5486bcad909e6239
- CHECK: passed

The native build passed zig build test. Separate local checkouts exercised claims, retries, expiry, server restart, restore, offline drafts and revoked access. The release experiments rejected 50 stale edits in 50 races and confirmed all 100 writes in follow-up lookups.
