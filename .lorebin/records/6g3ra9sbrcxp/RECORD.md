# Remove Hermes skill support

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T11:52:08.245Z
- TAGS: agents
- FILES: src/skill.zig, src/main.zig, tests/skill.sh, README.md
- SOURCE: c52v4ctw6b79
- VERIFIED: 2026-12-12
- ACTION: {"id":"6g3ra9sbrcxp","action":"create","statement":"47b1718accf3efc5514d6cea74650e40817449b472ba5747c2d03f828bde0695","created":{"at":"2026-12-12T11:52:08.245Z"},"data":{}}
- ACTION: {"id":"import-6g3ra9sbrcxp","action":"close","statement":"47b1718accf3efc5514d6cea74650e40817449b472ba5747c2d03f828bde0695","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Removed `hermes` from `skill.Agent`, personal and project skill locations, detection (`HERMES_HOME`, `~/.hermes`), CLI usage text, `README.md` and `tests/skill.sh`. Kept coverage for local edits, `--force`, extra files in a skill directory, custom `CLAUDE_CONFIG_DIR` overrides (including path-collision merging and directories outside `$HOME`), and symlinks using Claude and OpenCode.

## Verification

`zig build`, `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed (8/8 steps, 7/7 unit tests plus `tests/cli.sh` and `tests/skill.sh`). Verified no remaining `hermes` references across source files, tests and documentation.
