# Manage the embedded Lorebin skill for coding agents

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T05:46:05.466Z
- TAGS: agents
- FILES: src/main.zig, src/skill.zig, build.zig, build.zig.zon, skills/lorebin/SKILL.md, tests/skill.sh, tests/release.sh, README.md
- SOURCE: weqyvgqnnzv9
- VERIFIED: 2026-12-12
- ACTION: {"id":"c52v4ctw6b79","action":"create","statement":"b349eaa2e74ae340b5b88bbde96ede2356806ed0fa4fb0fc6222033ff8e60e4e","created":{"at":"2026-12-12T05:46:05.466Z"},"data":{}}
- ACTION: {"id":"import-c52v4ctw6b79","action":"close","statement":"b349eaa2e74ae340b5b88bbde96ede2356806ed0fa4fb0fc6222033ff8e60e4e","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

`lorebin skill show` prints the guide embedded from `skills/lorebin/SKILL.md`. The installed file directs the agent to read the guide from the current binary. The commands work outside a Lorebin project.

`setup`, `status` and `remove` group agents by installation path. Codex and Pi share a personal file. Antigravity and Hermes join them for project installs. Claude Code uses its own directory. Hermes requires trust at the Git root for project skills. Lorebin leaves trust settings alone.

The CLI checks every selected file before making changes. It treats an edited installation as unmanaged, so removal preserves local edits and replacement requires `setup --force`.

## Verification

`zig build test --summary all` and `zig build test -Doptimize=ReleaseSafe --summary all` passed. The CLI tests used temporary profiles to check detection, shared paths, project discovery, profile overrides, JSON, dry runs, repeated operations, local edits and symlinks. The skill-creator validator accepted the generated file in a temporary Hermes profile. I did not launch the agents or install skills in personal profiles.

`zig build release --summary all` built all four archives. After generating `SHA256SUMS` in `zig-out/releases`, `sh tests/release.sh v0.1.1` verified the archives and compared the installed macOS binary's guide with the source file byte for byte.
