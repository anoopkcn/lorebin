# The 0.19.1 upgrade archived all 205 records from the 0.18.1 tag

- TYPE: note
- CREATED: 2026-12-25T13:20:20.131Z
- UPDATED: 2026-12-25T13:20:20.131Z
- FILES: src/model/upgrade.zig, src/storage/upgrade.zig, tests/release.sh
- DATA: {"archived_records":205,"existing_actions":158,"attachments":3,"unknown_outcomes":122,"required_fixes":0}
- CONTEXT: from=0.18.1
- CONTEXT: to=0.19.1
- CONTEXT: checkout=standalone
- ACTION: {"id":"87yxbf4wpyqr","action":"create","statement":"42dae47beca8d511118e09d69cf10922a2e55cdeedb896ef3dd7b8bba8991e1d","created":{"at":"2026-12-25T13:20:20.131Z","actor":"akc"},"data":{}}

On macOS arm64, I built the old CLI from v0.18.1 and used it to index a temporary copy of the records tracked at that tag. After running `lorebin sync --upgrade` with the 0.19.1 candidate, I retrieved each archived revision with `show ID --revision HASH --format markdown`. All 205 matched the originals byte for byte. All 158 existing actions retained their operation, time, actor and data. All three attachments matched. The 122 closed tasks had unknown outcomes and `doctor` reported no required fixes.

## Evidence

The release test repeats the conversion on a clean export of the tag, checks the counts and runs a second preview. The byte comparisons used a separate checkout with a preexisting index. The test did not cover a shared host.
