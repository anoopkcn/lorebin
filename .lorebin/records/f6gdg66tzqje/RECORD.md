# Update the installed agent skills whenever the Lorebin skill changes

- TYPE: rule
- CREATED: 2026-12-22T01:11:08.194Z
- UPDATED: 2026-12-22T01:20:16.736Z
- FILES: skills/lorebin/SKILL.md, src/skill.zig
- SUBJECT: skill.install
- ACTION: {"id":"f6gdg66tzqje","action":"create","statement":"3d6ada457d3daa986b863a6cd75707410ab6674c415ca06dd465bb08415fc618","created":{"at":"2026-12-22T01:11:08.194Z","actor":"akc"},"data":{}}
- ACTION: {"id":"et8y8z2xhxfq","action":"edit","statement":"0bd6f2e5c58d66c65271e84e36b65ee039b384431c3ac03d2a39be6e2b7fdf12","created":{"at":"2026-12-22T01:20:16.736Z","actor":"akc"},"data":{}}

After changing skills/lorebin/SKILL.md, run `zig build` and then `zig-out/bin/lorebin skill --setup` in the same piece of work. Build first because the skill is embedded in the binary, so an older binary installs the older text. Confirm with `zig-out/bin/lorebin skill --status` that every installed guide reads current. If setup reports a modified copy, ask before using --force because it overwrites local edits.

## Evidence

On 2026-12-22 the installed guides for Claude, Codex, Pi, OpenCode and Antigravity were outdated. The Claude copy still listed overrides and corroborates after the repository had moved to extends and revisits.

## Rationale

Agents read the installed copy, not the one in the repository. An outdated copy teaches them verbs and defaults that Lorebin no longer uses.

## Released guides

When revising a released guide, add the SHA-256 digest of the previous `SKILL.md` to `previous_sha256` in `src/skill.zig` before building. Setup uses these digests to recognize and upgrade unchanged copies. Without the digest it treats them as unrecognized and will not replace them without --force.
