# Update the installed agent skills whenever the Lorebin skill changes

- TYPE: rule
- CREATED: 2026-12-22T01:11:08.194Z
- UPDATED: 2026-12-28T03:04:15.795Z
- FILES: skills/lorebin/SKILL.md
- SUBJECT: skill.install
- ACTION: {"id":"f6gdg66tzqje","action":"create","statement":"3d6ada457d3daa986b863a6cd75707410ab6674c415ca06dd465bb08415fc618","created":{"at":"2026-12-22T01:11:08.194Z","actor":"akc"},"data":{}}
- ACTION: {"id":"et8y8z2xhxfq","action":"edit","statement":"0bd6f2e5c58d66c65271e84e36b65ee039b384431c3ac03d2a39be6e2b7fdf12","created":{"at":"2026-12-22T01:20:16.736Z","actor":"akc"},"data":{}}
- ACTION: {"id":"wbzjec04126d","action":"edit","statement":"02bb742f48cd1c6a617e957d23770f9c572c0f8f20d3b8ae92eee0b2ab8790dd","created":{"at":"2026-12-28T03:04:15.755Z","actor":"akc"},"data":{}}
- FILES: src/interfaces/cli/skill.zig
- ACTION: {"id":"kznnz6pfcm79","action":"edit","statement":"01bbaa203141013976d0def375389689b748604426aab83be233ba4f030c757c","created":{"at":"2026-12-28T03:04:15.776Z","actor":"akc"},"data":{}}
- ACTION: {"id":"zkd7rg88jyxv","action":"edit","statement":"1a64ff56ba15ee29a2d2b2b7684cb67ea5c418d0f97e21c486c71185c8aa1f4a","created":{"at":"2026-12-28T03:04:15.795Z","actor":"akc"},"data":{}}

After changing skills/lorebin/SKILL.md, run `zig build` and then `zig-out/bin/lorebin skill --setup` in the same piece of work. Build first because the skill is embedded in the binary, so an older binary installs the older text. Confirm with `zig-out/bin/lorebin skill --status` that every installed guide reads current. Setup always overwrites the installed skill and hook, including local edits, so the binary keeps no digests of earlier versions.

## Evidence

On 2026-12-22 the installed guides for Claude, Codex, Pi, OpenCode and Antigravity were outdated. The Claude copy still listed overrides and corroborates after the repository had moved to extends and revisits.

## Rationale

Agents read the installed copy, not the one in the repository. An outdated copy teaches them verbs and defaults that Lorebin no longer uses.

On 2026-12-28 the user decided that setup always overwrites the installed skill and hook. This replaced the list of earlier digests and the --force flag.
