# Phase 1 - Optimize catalog loading and benchmark search scalability

- TYPE: task
- STATUS: OPEN
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Reduce the cost of searching unchanged projects while preserving detection of edits made outside Lorebin. Establish a baseline for many small projects before combining their results.

## Acceptance criteria

- The benchmark separates file checks, parsing and query time and reports the effect of the optimization across project sizes.
- Local search and context still find new records and same-size edits immediately and exclude deleted records.
- Repeating a query against unchanged records returns the same IDs, excerpts and ordering as before.

## Verification

Run `zig build test`. Compare ReleaseSafe builds on the same fixtures, including 20 projects with 200 records each and four with 1,000 each. Record the machine, run count and median timings. Compare warm caches, missing indices and an external edit.

## Next step

Use the [existing generator](../20261211-kzsqjw6nyw/bench.py) to measure where `Catalog.load` spends time below and above the 256-record cache threshold. Check which records `src/index.zig` needs to parse for a rare query.
