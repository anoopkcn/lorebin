# Update the pinned TMP check after removing link

- TYPE: task
- STATUS: OPEN
- CREATED: 2026-12-26T10:16:22.771Z
- UPDATED: 2026-12-26T10:16:22.771Z
- FILES: .github/workflows/tmp.yml, CONTRIBUTING.md
- ACTION: {"id":"mbgrtcfyk8bm","action":"create","statement":"30a8588335057ced8b15ccf1314fd07bd0ad8ed826a22fff9ecc9b7171e3398d","created":{"at":"2026-12-26T10:16:22.771Z","actor":"akc"},"data":{}}

Commit 8282260 removed `lorebin link` and `lorebin unlink`. The TMP check that `.github/workflows/tmp.yml` pins at `db25a22` still previews relationships with `lorebin link`, so that workflow fails from this commit onward.

A version of `implementations/check-lorebin.cjs` that uses `link` when it exists and `edit --link` otherwise passed all 10 tests in four combinations: TMP `db25a22` and `1d78b6a`, each with Lorebin 0.20.2 and with this branch.

After TMP has a commit with that change, update the commit in `.github/workflows/tmp.yml` and the matching links in `CONTRIBUTING.md`, `README.md` and `website/docs/index.html`. TMP `main` is already at 0.2.0 while these pages describe the 0.1.0 draft. Either branch the fix from `db25a22` to stay on 0.1.0, or check the 0.2.0 wording before moving the pin.

## Next step

Wait for the TMP repository to commit a check that supports edit --link, then move the pin.
