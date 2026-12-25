# Overlap the cache read with the file checks

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T01:38:53.142Z
- TAGS: performance
- FILES: src/Catalog.zig, src/Project.zig, tests/cli.sh
- SOURCE: 1rhmdmgmzqqn
- ACTION: {"id":"hks98fx92474","action":"create","statement":"44c7425d2836dee0ab5efa2aebfc9402f682adb40e134cdea1d0fcc36af22fe8","created":{"at":"2026-12-12T01:38:53.142Z"},"data":{}}
- ACTION: {"id":"import-hks98fx92474","action":"close","statement":"44c7425d2836dee0ab5efa2aebfc9402f682adb40e134cdea1d0fcc36af22fe8","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution (2026-12-12)

`Catalog.load` now runs two passes. In the first, up to `max_checkers` (4) tasks stat every listed file while the calling task reads the cache, and the calling task then helps finish the checks. In the second, every task parses each checked record from its cached text or from disk, as before. The stamp is still formatted from the stat taken before the file is read. After either pass, a failure returns the first error in ID order. Without that early return, a failed check left earlier slots in the checked state, and the final loop reached `unreachable`.

`Project.ids` reads directory entries through a `Dir.Reader` with a 64 KiB buffer, in batches of 256 entries.

`tests/cli.sh` now restores full owner permissions before removing its temporary directory, so a failed run that leaves a directory at mode 000 still cleans up.

## Verification (2026-12-12)

`zig build test --summary all` passes all 7 steps and 7 unit tests. A new CLI test makes the last record in ID order unreadable and expects `ls` to exit 1 with `AccessDenied`; it is skipped when running as root. The build before the early return panicked there with exit 134 ("reached unreachable code"), and the fixed build exits 1. A record that cannot be checked gave the same exit 1 and `AccessDenied` as commit 8f3be97 at 100 and 1000 records.
