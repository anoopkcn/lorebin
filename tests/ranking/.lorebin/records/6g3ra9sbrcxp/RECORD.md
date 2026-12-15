# Remove Hermes skill support

- TYPE: task
- CREATED: 2026-12-12T11:52:08.245Z
- STATUS: CLOSED
- TAGS: agents
- FILES: src/skill.zig, src/main.zig, tests/skill.sh, README.md
- SOURCE: c52v4ctw6b79
- VERIFIED: 2026-12-12

## Resolution

Removed `hermes` from `skill.Agent`, personal and project skill locations, detection (`HERMES_HOME`, `~/.hermes`), CLI usage text, `README.md` and `tests/skill.sh`. Kept coverage for local edits, `--force`, extra files in a skill directory, custom `CLAUDE_CONFIG_DIR` overrides (including path-collision merging and directories outside `$HOME`), and symlinks using Claude and OpenCode.

## Verification

`zig build`, `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed (8/8 steps, 7/7 unit tests plus `tests/cli.sh` and `tests/skill.sh`). Verified no remaining `hermes` references across source files, tests and documentation.
