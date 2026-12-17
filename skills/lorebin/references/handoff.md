# Resume or hand off a task

## Resume work

`lorebin resume` lists unfinished work. Read a handoff with `lorebin resume ID` or the whole record with `lorebin show ID --full`.

Compare metrics with `lorebin recall --brief --file PATH --dependency NAME=VERSION`.

Check the objective, dependencies and next step against the request. For summaries, report the next step. Preserve records and suggestions during read-only work.

Use `lorebin verify ID` to check a finding or `lorebin verify --stale --limit 5` to find changed inputs. Supply current versions with `--tool NAME=VERSION` or `--dependency NAME=VERSION`. Report conflicts and what needs retesting. Check unknowns before relying on approximate dates or file times.

## Leave work for someone else

Name the workload and version in the observation title. Record settings, measurements and failures before evidence expires. Check `show ID` against the output. Cite the observation with `--based-on ID` in decisions.

Keep unfinished work open. Describe failures, unknowns and blockers. The last nonempty `Attempts`, `Findings`, `Progress` or `Resolution` section in file order supplies the progress summary. `resume` also shows earlier attempts.

Record what you checked and what remains untested. After a check, use `--verified YYYY-MM-DD` for the UTC date or `--verified now` to include the platform and available Git state. Supply relevant versions and paths with `--tool NAME=VERSION`, `--dependency NAME=VERSION` and `--input PATH`. Read `.result.checks` with `show ID --full --json`.

Leave one concrete action in `Next step`. Read the existing section before replacing it because replacement also removes subsections.

```sh
lorebin edit ID --append Findings -m "The preview serves the site at /, but production uses /docs/."
lorebin edit ID --replace "Next step" -m "Serve the preview at /docs/ and follow the install link."
lorebin resume ID
```

Check the summary. Include the full task ID, next action and blockers. Keep `.lorebin/cache/` out of Git.
