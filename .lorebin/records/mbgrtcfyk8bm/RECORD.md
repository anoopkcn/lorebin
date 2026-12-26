# Update the pinned TMP check after removing link

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-26T10:16:22.771Z
- UPDATED: 2026-12-26T10:34:12.379Z
- FILES: .github/workflows/tmp.yml, CONTRIBUTING.md
- ACTION: {"id":"mbgrtcfyk8bm","action":"create","statement":"30a8588335057ced8b15ccf1314fd07bd0ad8ed826a22fff9ecc9b7171e3398d","created":{"at":"2026-12-26T10:16:22.771Z","actor":"akc"},"data":{}}
- ACTION: {"id":"0k732vj7sg79","action":"edit","statement":"d4490f7efa5c86e6dc39310778eddd5cb25685189c8fcac5bb4bc110b7b21c01","created":{"at":"2026-12-26T10:34:12.379Z","actor":"akc"},"data":{}}
- ACTION: {"id":"jd769f5t9tv7","action":"close","statement":"d4490f7efa5c86e6dc39310778eddd5cb25685189c8fcac5bb4bc110b7b21c01","created":{"at":"2026-12-26T10:34:12.379Z","actor":"akc"},"data":{"claim":"c-jm4wx1xek8nz","result":"completed"}}

Commit 8282260 removed `lorebin link` and `lorebin unlink`. The TMP check that `.github/workflows/tmp.yml` pins at `db25a22` still previews relationships with `lorebin link`, so that workflow fails from this commit onward.

A version of `implementations/check-lorebin.cjs` that uses `link` when it exists and `edit --link` otherwise passed all 10 tests in four combinations: TMP `db25a22` and `1d78b6a`, each with Lorebin 0.20.2 and with this branch.

After TMP has a commit with that change, update the commit in `.github/workflows/tmp.yml` and the matching links in `CONTRIBUTING.md`, `README.md` and `website/docs/index.html`. TMP `main` is already at 0.2.0 while these pages describe the 0.1.0 draft. Either branch the fix from `db25a22` to stay on 0.1.0, or check the 0.2.0 wording before moving the pin.

