# Corrections and linked identifiers raised complete engineering searches to 33 of 39

- TYPE: observation
- CREATED: 2026-12-18T00:39:07.407Z
- UPDATED: 2026-12-18T00:44:03.384Z
- FILES: src/recall_rank.zig, benchmark/packs/engineering.json
- SOURCE: 3s0anxwtefr0
- BASED-ON: 3j3h5cdszcn7
- COMMAND: zig build benchmark -- --pack engineering --baseline tests/benchmark/runs/2026-12-18
- METRIC: supported=39
- METRIC: firstBefore=17
- METRIC: firstAfter=31
- METRIC: completeBefore=23
- METRIC: completeAfter=33
- METRIC: singleComplete=15
- METRIC: multipleComplete=18
- METRIC: lostPasses=0
- METRIC: largeComplete=33
- METRIC: extraNotes=1000
- METRIC: standardFirst=52
- METRIC: typoFirst=52

All 15 single-note cases and 18 of 24 multi-note cases had complete evidence. The six remaining misses require elapsed recovery time or a per-node allocation. All nine gaps returned related notes. The standard pack and its typo variants returned useful evidence first in all 52 supported cases. The benchmark imports plain findings. Separate CLI tests cover approved decisions, missing conditions, conflicts and explicit evidence links.

## Applicability

Engineering pack dd3d74d505e4 with three notes and 2400 bytes per question. All cases were visible during development. The CLI replay used binary b2f399101325. After cleanup, binary 6bc8f8511b5c returned the same rankings on all 48 histories, both with and without 1000 extra notes. The larger run used seed 42.
