# Phase 5 - Resolve cross-project sources and preserve provenance

- TYPE: task
- STATUS: CLOSED
- DEPENDS-ON: 20261212-rcqvbc1rya
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam, 20261212-xxxptmgmjz
- FILES: src/Record.zig, src/Project.zig, src/Registry.zig, src/Catalog.zig, src/main.zig, src/source.zig, src/index.zig, src/help.zig, tests/cli.sh, README.md
- VERIFIED: 2026-12-13

## Objective

Let a record cite evidence in another project and preserve the source of a contribution after acceptance.

## Acceptance criteria

- A qualified `SOURCE` combines the project ID and full record HUID. Unqualified links and `ref` lookups remain local unless the caller supplies a qualified reference.
- Diagnostics distinguish an unavailable project from a missing target in an available project. Both situations leave unrelated local work usable.
- Accepted contributions can record their source in `ORIGIN`. Keep `SUPERSEDES` and `DEPENDS-ON` local.

## Resolution

Use `PROJECT/ID` with both full IDs for a qualified reference. For example, `lorebin new "Check the build cache" --source p-20261212-k7mx4p9q2v/20261030-r3nw8v2bk5` checks the record in the selected checkout. A qualified `ref` checks the same target and then finds its citations in the current checkout. A local `ref` skips both parts of a qualified reference.

`new --origin` records one qualified ID without requiring the sender to be online. This lets [Phase 6](../20261212-rcqw0g4v0y/RECORD.md) preserve the source when accepting a contribution. The search cache rebuilds at version 8 so existing Markdown gets parsed with the new property.

`doctor` groups qualified links by project and checks one checkout at a time. It reports an unavailable project, an ambiguous checkout or a missing target at the link's original line. Local dependencies and replacements stay within the current checkout.

## Verification

On macOS with Zig 0.17.1, `zig build test`, `zig build test -Doptimize=ReleaseSafe` and `sh tests/smoke.sh zig-out/bin/lorebin` passed. The CLI fixture covered overlapping record IDs, a legacy checkout without an ID, a move, ambiguous checkouts, an unavailable preference and a missing record in the preferred checkout. Local search and readiness stayed unchanged. Closing a task and appending to a note preserved their origins while the sender was offline.

With a limit of 32 open files, `doctor` checked 40 projects that shared a record ID. After I moved one checkout and removed the record from another, it reported both problems in one run. The local task stayed ready and `resume` reported no unresolved dependencies. The Linux and Windows x86_64 builds cross-compiled. I did not run them on those platforms.
