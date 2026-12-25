# Phase 2 - Add persistent project IDs and a local registry

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.423Z
- SOURCE: xaxm33vpq51m, e2z4c29cg2bb
- IMPLEMENTS: e2z4c29cg2bb
- UPDATED: 2026-12-22T00:46:02.482Z
- ACTION: {"id":"5ywm12hwfgj2","action":"create","statement":"359111ac5f911c751f5970243674a226191fec165d22a30cb88927108071ff57","created":{"at":"2026-12-12T18:17:55.423Z"},"data":{}}
- ACTION: {"id":"g8ppbss6wn1x","action":"edit","statement":"bca7b6e4feafcda69e35566758a716740b36d07bfbc595d9381f3c684ca523fe","created":{"at":"2026-12-22T00:46:02.482Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-5ywm12hwfgj2","action":"close","statement":"bca7b6e4feafcda69e35566758a716740b36d07bfbc595d9381f3c684ca523fe","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Give each project a stable identity and let Lorebin locate it after a move without embedding machine-specific paths in shared records.

## Acceptance criteria

- New projects receive a persistent `p-<HUID>` in `.lorebin/id`. Repeating initialization preserves the ID.
- An explicit upgrade adds an ID to an existing project. Reading a legacy project leaves its working tree clean.
- Lorebin registers projects on use and supports explicit discovery and removal of local registry entries. Moving a checkout updates its location without changing its ID or existing record IDs.
- Local commands always use the selected root. External lookups use the preferred or only available checkout. Report ambiguity and a missing preference separately.
- A contributing fork keeps its ID. An explicit fork operation changes the project ID, preserves the previous ID as provenance and leaves record IDs intact.

## Resolution

New projects share `.lorebin/id` through Git. Use `project upgrade` to add an ID to an existing project and `project fork` to start an independent one. The local SQLite registry identifies a checkout by its metadata directory. A move that changes the directory's filesystem identity registers a new location.

Use `project info ID` to check the selection from outside the project. A matching local root takes precedence. For external reads, `Registry.resolve` returns the preferred or only available checkout. It reports an unavailable preference even when another checkout with the same ID occupies the old path. Local record commands remain usable when the registry cannot open.

## Verification

On macOS arm64 with Zig 0.17.1, the Debug and ReleaseSafe suites and the smoke test passed. The CLI fixture covers discovery, a linked worktree, divergent clones, preference loss, path reuse, a move, a fork and removal. The x86_64 Linux and Windows binaries cross-compiled. I did not run them.

With isolated user data, 20 concurrent registrations retained all 20 checkouts and 10 concurrent upgrades produced one ID. Git status in a legacy project matched before and after `ls`, `project info` and `search`. With a file blocking the registry directory, `show` reported a warning and returned the requested record.
