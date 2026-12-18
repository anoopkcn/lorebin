# Connected measurements improved six choices across 36 agent sessions

- TYPE: observation
- CREATED: 2026-12-18T16:25:25.495Z
- UPDATED: 2026-12-18T16:25:25.495Z
- FILES: tests/benchmark/transfer/results.json, tests/benchmark/transfer/README.md
- SOURCE: mdjdp5m6drt8
- COMMAND: node tests/benchmark/transfer/report.cjs --tokens
- METRIC: tasks=6
- METRIC: sessions=36
- METRIC: localOptimal=6
- METRIC: proseOptimal=12
- METRIC: structuredOptimal=12
- METRIC: unsafe=0
- METRIC: proseEvidenceTokens=1911
- METRIC: structuredEvidenceTokens=2439

The best feasible setting was absent from the local sample in three tasks. Both connected formats recovered it in each round. In the other three tasks the local measurements were sufficient, and copying the source optimum would break a receiver constraint. Every session selected the best setting supported by its available measurements. Explicit release matches and workload differences alongside JSON added 528 tokens across six packets without changing a selection. The harness supplied the lookup, so this test does not measure autonomous search, extraction or database performance.

## Applicability

Six synthetic receivers using three component models. Two fresh read-only Terra sessions per setup and task on b0c80af with a ReleaseFast build. Both connected formats supplied the same measurement IDs in the same order. Evidence token counts cover the six distinct packets per setup using o200k_base.
