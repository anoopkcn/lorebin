# add opencode support

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T06:13:21.732Z
- TAGS: agents
- FILES: src/skill.zig, src/main.zig, tests/skill.sh, README.md
- SOURCE: c52v4ctw6b79
- VERIFIED: 2026-12-12
- ACTION: {"id":"0scweq2bwe55","action":"create","statement":"9a01f9ea7b9e7846f5311329c0de3d4c83be602900c8d3c0475a09f257ecc3ab","created":{"at":"2026-12-12T06:13:21.732Z"},"data":{}}
- ACTION: {"id":"import-0scweq2bwe55","action":"close","statement":"9a01f9ea7b9e7846f5311329c0de3d4c83be602900c8d3c0475a09f257ecc3ab","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Added `opencode` to `skill.Agent` and the CLI usage text. OpenCode shares the agent-compatible `~/.agents/skills/lorebin/SKILL.md` file with Codex and Pi for personal installs and `.agents/skills/lorebin/SKILL.md` with Codex, Pi, Antigravity and Hermes for project installs.

`lorebin skill setup` detects OpenCode via `OPENCODE_CONFIG_DIR`, `~/.config/opencode`, `~/.local/share/opencode` and `opencode` on `PATH`. Updated `README.md` with OpenCode's personal and project skill directories.

## Verification

`zig build`, `zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` all passed (8/8 steps, 7/7 unit tests plus `tests/cli.sh` and `tests/skill.sh`). `tests/skill.sh` verified OpenCode auto-detection alongside other agents, shared personal setup/remove and `--project` setup. Live OpenCode sessions were not launched.
