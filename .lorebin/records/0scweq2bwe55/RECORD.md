# add opencode support

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T06:13:21.732Z
- TAGS: agents
- FILES: src/skill.zig, src/main.zig, tests/skill.sh, README.md
- SOURCE: c52v4ctw6b79
- VERIFIED: 2026-12-12

## Resolution

Added `opencode` to `skill.Agent` and the CLI usage text. OpenCode shares the agent-compatible `~/.agents/skills/lorebin/SKILL.md` file with Codex and Pi for personal installs and `.agents/skills/lorebin/SKILL.md` with Codex, Pi, Antigravity and Hermes for project installs.

`lorebin skill setup` detects OpenCode via `OPENCODE_CONFIG_DIR`, `~/.config/opencode`, `~/.local/share/opencode` and `opencode` on `PATH`. Updated `README.md` with OpenCode's personal and project skill directories.

## Verification

`zig build`, `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` all passed (8/8 steps, 7/7 unit tests plus `tests/cli.sh` and `tests/skill.sh`). `tests/skill.sh` verified OpenCode auto-detection alongside other agents, shared personal setup/remove and `--project` setup. Live OpenCode sessions were not launched.
