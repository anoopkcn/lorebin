# Measure when agents can reuse evidence from another project

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T16:18:12.133Z
- UPDATED: 2026-12-22T00:46:02.792Z
- FILES: tests/benchmark
- BASED-ON: t0chf31dzbfx
- PRODUCES: z429p0tbw5yn
- ACTION: {"id":"create","action":"create","revision":"44382d388773e54dc85796db5f8878f30d4e227ec2278d3305dd53313d41f8e1","created":{"at":"2026-12-18T16:18:12.133Z"},"data":{}}
- ACTION: {"id":"w9sfh5rx08sr","action":"edit","revision":"1ca67e588a8c8ae148a60792ab3a153635980d2934c627e4290660e1778d29ce","created":{"at":"2026-12-22T00:46:02.792Z","actor":"akc"},"data":{}}

## Resolution

Ran two rounds on six synthetic receiver projects. The results and regrader are in tests/benchmark/transfer. Replaying all 36 client logs confirmed one contract read per session. The 45 Node tests passed and zig build test passed all 14 steps. The experiment exercised the existing connected search, with a separate structured presentation in the harness. No product storage or API changes were made.
