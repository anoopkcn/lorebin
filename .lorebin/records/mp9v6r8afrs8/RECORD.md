# Exclude downloaded Zig packages from source scans

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-12T03:22:33.393Z
- TAGS: bug
- FILES: src/source.zig, tests/cli.sh, README.md
- SOURCE: deyzn03h8nda

## Findings

In a Git archive of `c6cdaa0`, `zig build` populated `zig-pkg/` with SQLite sources. Without a Git work tree, `lorebin todo` found 25 markers in those sources. After previewing the results in a disposable copy, I ran `todo --apply`. It created 25 tasks and changed six dependency files.

## Resolution

The directory walk shared by `todo` and `ref` skips `zig-pkg` at any depth, including when a caller names a file inside it.

## Verification

The new fixture in `tests/cli.sh` failed the `ref` check with the old binary. With the fix, the Debug and ReleaseSafe suites passed on macOS with Zig 0.17.1. In a separate project without Git, I copied the downloaded packages and added one TODO in `src/main.zig`. Both preview and apply returned only that file. The command created one task and `diff -qr` found no changes to the package tree.
