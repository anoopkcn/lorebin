# One context call matched four Lorebin reads in 12 scripted handoffs

- TYPE: note
- CREATED: 2026-12-28T08:26:17.386Z
- UPDATED: 2026-12-28T08:26:17.386Z
- FILES: prototype/README.md, prototype/results.json, prototype/compare.cjs, prototype/handoff.cjs, prototype/context.zig
- SOURCE: w0tp5m2hnc4a
- COMMAND: zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held
- ACTION: {"id":"ebvz1hqzwsr8","action":"create","statement":"3373bea43d118a29a1a015df39608d12eefdc2be3987782998c09dd39e660e69","created":{"at":"2026-12-28T08:26:17.386Z","actor":"akc"},"data":{"command":"zig build prototype -Doptimize=ReleaseSafe && node prototype/compare.cjs --held"}}

The separate SQLite prototype recovered the checkpoint and selected the expected action in 12 of 12 scripted scenarios. The existing handoff did so in 6. Adding evidence, a reasons trace and a file-specific rule lookup brought it to 12. A Markdown handoff kept current with later decisions and evidence also reached 12. This tests scripted readers with a known task, without measuring model behavior.

The prototype returned every required linked record in 31 of 44 held-out questions, compared with 34 for Lorebin at `f77d994`. It warned on 27 of its 31 complete results. Both returned the exact supporting sentence on the same 9 of 18 held-out project questions. The results favor testing a combined task read over the existing storage and search before changing the protocol. See `prototype/README.md` and `prototype/results.json` for the method and misses.
