# Phase 2 - Add persistent project IDs and a local registry

- TYPE: task
- STATUS: OPEN
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam, 20261212-xxxptmgmjz

## Objective

Give each project a stable identity and let Lorebin locate it after a move without embedding machine-specific paths in shared records.

## Acceptance criteria

- New projects receive a persistent `p-<HUID>` in `.lorebin/id`. Repeating initialization preserves the ID.
- An explicit upgrade adds an ID to an existing project. Reading a legacy project leaves its working tree clean.
- Lorebin registers projects on use and supports explicit discovery and removal of local registry entries. Moving a checkout updates its location without changing its ID or existing record IDs.
- Local commands always use the selected root. External lookups use the preferred or only available checkout. Report ambiguity and a missing preference separately.
- A contributing fork keeps its ID. An explicit fork operation changes the project ID, preserves the previous ID as provenance and leaves record IDs intact.

## Verification

Run `zig build test` with CLI fixtures using an isolated user data directory. Exercise initialization, legacy reads, upgrade, discovery, rename, move and registry removal. Compare Git status before and after read commands.

## Next step

Trace project initialization and discovery in `src/Project.zig` and `src/main.zig`. Add fixtures for a new project and a legacy project that only has records.
