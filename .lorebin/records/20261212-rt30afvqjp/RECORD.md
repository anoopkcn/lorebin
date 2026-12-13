# Score search ranking against a fixed set of queries

- TYPE: task
- STATUS: CLOSED
- TAGS: retrieval, acceptance
- FILES: build.zig, tests/ranking.sh, tests/ranking/queries.tsv, README.md, src/retrieval.zig, src/ContextQuery.zig, src/index.zig
- VERIFIED: 2026-12-13
- SOURCE: 20261212-rcqveb4420, 20261212-rcqvjgppke, 20261212-75p2ajhy4d, 20261212-w78zj7y8hy, 20261213-mfct0b5fa1

## Objective

Measure how often `lorebin search` finds the right investigation for a symptom or file. Use a fixed set of closed Lorebin tasks so changes to the live project cannot change the score.

## Findings

Lorebin 0.4.1 uses `search` for ranked results. The [existing benchmark](../20261212-75p2ajhy4d/bench.py) measures top-three hits on 12 sample records. It lacks queries against this project's closed tasks and does not print mean reciprocal rank.

## Background

In [Lauren Tan's interview](https://www.youtube.com/watch?v=JpZvKcq_OPQ), agents use a score to guide successive improvements. The earlier project benchmarks measured search speed. The ranking tests in `tests/cli.sh` check individual cases.

## Resolution

Run `zig build ranking` to print the rank of each target and both scores. The [fixture](../../../tests/ranking/.lorebin/records) contains 32 closed tasks copied from the repository at `15bfa64`. The [queries](../../../tests/ranking/queries.tsv) include ten based on symptoms, eight based on commit messages and two file-only lookups. Five text queries also specify a file. Two additional queries expect empty results.

The script copies the fixture to a temporary directory, checks links, runs `sync` and uses `search --local --cached --max-bytes 8000 --json`. It reads `.result.matches[].record.id` in order. A target missing from the returned results contributes zero to both scores. Empty-result checks are scored separately.

## Baseline

With Zig 0.17.1 on arm64 macOS and the Debug build containing the verification and similar-task changes, 18 of 20 targets ranked in the first three results (90.0%). The mean reciprocal rank was 0.9250. Both negative queries returned no matches. These queries draw on known investigations and measure regressions on this fixture only.

The two targets outside the first three both ranked fourth. The query `matched word missing from short excerpt` targeted `20261211-trt1nm887s`. The query `show newest tasks first` targeted `20261212-54f0zpyh84`.

## Verification

Two runs of `zig build ranking` printed identical ranks and scores. I also compared the script's output with and without Git on `PATH` and checked that all 32 copied records matched the originals byte for byte. The benchmark covers local search. Connected ranking and the [manual handoff check](../20261212-67t15df8nc/RECORD.md) remain separate.
