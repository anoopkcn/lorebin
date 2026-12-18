# Measure when agents can reuse evidence from another project

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-18T16:18:12.133Z
- UPDATED: 2026-12-18T16:25:25.509Z
- FILES: tests/benchmark
- BASED-ON: t0chf31dzbfx

## Resolution

Ran two rounds on six synthetic receiver projects. The results and regrader are in tests/benchmark/transfer. Replaying all 36 client logs confirmed one contract read per session. The 45 Node tests passed and zig build test passed all 14 steps. The experiment exercised the existing connected search, with a separate structured presentation in the harness. No product storage or API changes were made.
