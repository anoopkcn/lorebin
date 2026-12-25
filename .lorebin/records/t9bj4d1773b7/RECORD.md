# Avoid EPERM stack trace and noisy registration warnings in macOS sandboxes

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-13T22:26:38.638Z
- SUGGESTION: s-brafyh64rc3a
- FILES: src/Registry.zig, src/sqlite.zig, src/main.zig, tests/cli.sh
- VERIFIED: 2026-12-13
- ACTION: {"id":"t9bj4d1773b7","action":"create","statement":"0835582bd727d52685b8c65d7829fef8d96d0ef59d39ae273c9a11637e99a084","created":{"at":"2026-12-13T22:26:38.638Z"},"data":{}}
- ACTION: {"id":"import-t9bj4d1773b7","action":"close","statement":"0835582bd727d52685b8c65d7829fef8d96d0ef59d39ae273c9a11637e99a084","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Original report

Running local commands (`zig-out/bin/lorebin ls` and `zig-out/bin/lorebin doctor`, Debug build) inside a macOS workspace sandbox exited 0, but printed a Zig `unexpected errno: 1` (`EPERM`) stack trace and `Could not register <path>: Unexpected` on stderr.

`src/main.zig` calls `Registry.openLocal` eagerly for local commands (`ls`, `ready`, `show`, `sync`, `append`, `close`, `todo`, `doctor`, `resume`), and `Registry.open` calls `Dir.cwd().realPathFileAlloc(init.io, path, arena)` on `~/.local/share/lorebin`. When macOS Seatbelt denies access with `EPERM`, Zig's `dirRealPathFilePosix` hits `unexpectedErrno` instead of returning `AccessDenied`.

This matters because coding agents on macOS commonly run inside workspace sandboxes that block `~/.local/share`, making routine local commands noisy even when they do not need the registry.

Not yet verified: whether a stripped `ReleaseSafe` build (as built for releases in `build.zig`) also prints the `unexpected errno: 1` message/trace, and whether opening the path directly without `realPathFileAlloc` (or deferring/quieting registration on `EPERM`/`AccessDenied`) resolves it. Reproduce by running `lorebin ls` under a macOS `sandbox-exec` profile that denies read/write to `~/.local/share/lorebin`.

## Findings

With Zig 0.17.1 on Apple silicon, I reproduced the warning by denying reads and writes to a temporary `$XDG_DATA_HOME/lorebin` with `sandbox-exec`. Before the fix, `ls` returned the requested task and exited 0 in both builds. Debug printed a stack trace and a registration warning. The stripped ReleaseSafe binary printed only the warning.

## Resolution

Lorebin opens the registry directory before resolving its path. This lets Zig report a sandbox denial as `PermissionDenied`. If SQLite cannot open the database file, Lorebin checks the underlying system error. SQLite can retry a failed create in read-only mode and report a missing file, so Lorebin checks whether it can write to the directory in that case. Read-only SQLite write errors map to `AccessDenied` in `sqlite.check`.

Automatic registration stays quiet when permissions prevent it. Local commands still register moved checkouts when possible and can use a readable registry when registration fails. Commands that require the registry still report access errors.

## Verification

`zig build test` and `zig build test -Doptimize=ReleaseSafe` passed all 13 unit tests and both shell suites on macOS. The CLI tests cover denied directory and database access, a moved checkout with a read-only registry and the original macOS sandbox failure when `sandbox-exec` is available.

I ran the Debug and packaged ReleaseSafe binaries with the registry blocked. Local commands including `ls`, `doctor`, `append` and `close` succeeded with empty stderr. `inbox`, `project connect` and `search --connected` exited 1 with `PermissionDenied`. A corrupt database still produced a warning. Both binaries passed `tests/smoke.sh`. All release targets built. I ran only the macOS arm64 binaries.
