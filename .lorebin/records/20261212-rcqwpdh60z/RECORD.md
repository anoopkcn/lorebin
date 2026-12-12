# Phase 5 - Resolve cross-project sources and preserve provenance

- TYPE: task
- STATUS: OPEN
- DEPENDS-ON: 20261212-rcqvbc1rya
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Let a record cite evidence in another project and preserve the source of a contribution after acceptance.

## Acceptance criteria

- A qualified `SOURCE` combines the project ID and full record HUID. Unqualified links and `ref` lookups remain local unless the caller supplies a qualified reference.
- Diagnostics distinguish an unavailable project from a missing target in an available project. Both situations leave unrelated local work usable.
- Accepted contributions can record their source in `ORIGIN`. Keep `SUPERSEDES` and `DEPENDS-ON` local.

## Verification

Run `zig build test`. Use two projects with overlapping record IDs. Check parsing, qualified and local lookups, and `doctor` before and after moving a project, making it unavailable and removing a cited record. Confirm that local task readiness stays unchanged.

## Next step

Inspect how `src/Record.zig` parses links and how `src/Catalog.zig` checks targets. Add examples for a local ID, a qualified source and malformed project IDs.
