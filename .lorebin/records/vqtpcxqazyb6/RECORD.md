# A live task claim blocks suggestion merges that would change the record

- TYPE: fact
- CREATED: 2026-12-24T05:28:53.783Z
- UPDATED: 2026-12-24T05:28:53.783Z
- FILES: src/Suggestion.zig, src/main.zig, src/Registry.zig, tests/lifecycle.sh
- ACTION: {"id":"create","action":"create","revision":"ce85729ad91461178579e7570484f89a14ac2842b1ed29dac547a5c0322d59b4","created":{"at":"2026-12-24T05:28:53.783Z","actor":"akc"},"data":{}}

A plain `accept ID` retry recovers its merge target from the registry. The old CLI checked for a claim only when the caller supplied `--into`. `Suggestion.accept` now checks the resolved target before committing the reservation if the merge would write the file. A blocked first attempt stays pending. A blocked retry keeps its reservation. If the record already contains the suggestion, the retry can acknowledge it without changing the revision held by the worker.

## Evidence

The new regression test in `src/Registry.zig` reproduced the unintended write before the fix. It now covers claims before and after the write and confirms that the worker can finish. `zig build test` passed all 89 Zig tests and 14 CLI scripts. The lifecycle script also passed with an added check for a pending first attempt.
