# Keep retrieval local and give each shared work queue one authority

- TYPE: finding
- CREATED: 2026-12-18T18:13:12.947Z
- UPDATED: 2026-12-18T18:13:12.947Z
- FILES: tests/benchmark/design/README.md
- BASED-ON: 2abqsybe1jn8, 876e4h95ncv7, ygj5pzq5495z, gcztq9hvsa9x

A record carries a stable identity and revision. An observation can identify a producing run and event. An attempt identifies the worker entitled to publish. Keep authorized work separate from suggestions. Treat outside observations as leads and save a local reproduction before using them to change local policy.

Standalone checkouts can keep Markdown and a rebuildable SQLite index. A durable coordination database needs to survive index rebuilds. Projects that need exclusive work claims across machines can select a self-hosted authority with revision checks, expiring claims, retry receipts and a fresh generation after restore. A disconnected shared client can keep private drafts and explicitly permitted snapshots. Do not silently turn it into a second authority.

## Applicability

Design recommendation for standalone and optionally shared projects. Queue operations and execution identities remain proposed features.

## Evidence

Separate checkouts diverged, one transaction owner prevented conflicting claims and focused connected lookups found 27 of 28 designated historical sources. Filtering a pooled full-text index let hidden rows affect visible rankings.
