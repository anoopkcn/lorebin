# Keep retrieval local and give each shared work queue one authority

- TYPE: fact
- CREATED: 2026-12-18T18:13:12.947Z
- UPDATED: 2026-12-22T01:05:00.071Z
- FILES: tests/benchmark/design/README.md
- BASED-ON: 876e4h95ncv7, gcztq9hvsa9x
- ACTION: {"id":"create","action":"create","revision":"a08da3ec2346dc78573d678e583bea64fa9a98fa2225ecc7d5f029e4c20fa7c1","created":{"at":"2026-12-18T18:13:12.947Z"},"data":{}}
- ACTION: {"id":"6v2vd4x5zjng","action":"edit","revision":"6f37540725d5e5053cf61146de2094292a0b99694797a954e8c6fdfb70946bfc","created":{"at":"2026-12-22T01:05:00.059Z","actor":"akc"},"data":{}}
- ACTION: {"id":"mbaspgn687kj","action":"edit","revision":"3c292be28e9c6759fc9e5733b21a3935cf26d6134366999d488f1364f520bb20","created":{"at":"2026-12-22T01:05:00.071Z","actor":"akc"},"data":{}}

A record carries a stable identity and revision. An observation can identify a producing run and event. An attempt identifies the worker entitled to publish. Keep authorized work separate from suggestions. Treat outside observations as leads and save a local reproduction before using them to change local policy.

Standalone checkouts can keep Markdown and a rebuildable SQLite index. A durable coordination database needs to survive index rebuilds. Projects that need exclusive work claims across machines can select a self-hosted authority with revision checks, expiring claims, retry receipts and a fresh generation after restore. A disconnected shared client can keep private drafts and explicitly permitted snapshots. Do not silently turn it into a second authority.

## Applicability

Design recommendation for standalone and optionally shared projects. Queue operations and execution identities remain proposed features.

## Evidence

Separate checkouts diverged, one transaction owner prevented conflicting claims and focused connected lookups found 27 of 28 designated historical sources. Filtering a pooled full-text index let hidden rows affect visible rankings.
