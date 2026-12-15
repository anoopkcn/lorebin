# Document all commands and options in the README

- TYPE: task
- CREATED: 2026-12-12T03:24:12.155Z
- STATUS: CLOSED
- FILES: README.md

## Resolution

The README keeps the quick start and adds a linked reference for all 15 commands. The reference covers global options, aliases, repeated options, required combinations and the scope of source scans.

## Verification

I compared the command headings and option spellings against the `Command` enum and argument parser in `src/main.zig`. All 15 commands and 22 option and separator spellings were present. All 22 internal links resolved to headings, and `sh -n` accepted all 16 shell examples.

I ran the CLI examples with the built binary, substituting a generated short ID and placing a TODO on line 42 of a temporary source file. I checked the preview before applying it. The sample query found the expected resolution in `tests/zenv`. The documented `zig build` and `zig build test` commands passed with Zig 0.17.1.
