# Resume or hand off a task

## Resume work

Start with `lorebin show ID`. Use `--full` if the summary omits needed evidence or `lorebin ref ID` if you need incoming references.

Compare the objective, unresolved dependencies and proposed next step with the user's request. If asked for a summary, report the next step without taking it. Leave records and suggestions untouched during read-only work.

Use `lorebin show ID --evidence` to check a finding or `lorebin show --stale --limit 5` to find changed inputs. Supply current versions with `--tool NAME=VERSION` or `--dependency NAME=VERSION`. Inspect unknown conditions before relying on a check. Date-only records and file times give approximate results.

## Leave work for someone else

Keep the task open. Explain what you established, which approaches failed, what remains uncertain and what blocks progress. The summary uses the last nonempty `Attempts`, `Findings`, `Progress` or `Resolution` section in file order. Appending to an earlier section can leave an older conclusion in the summary.

Record what you checked and what remains untested. After a check, use `--verified YYYY-MM-DD` for the UTC date or `--verified now` to include the platform and available Git state. Supply relevant versions and paths with `--tool NAME=VERSION`, `--dependency NAME=VERSION` and `--input PATH`. Read `.result.checks` with `show ID --full --json`.

Leave one concrete action in `Next step`. Read the existing section before replacing it because replacement also removes subsections.

```sh
lorebin edit ID --append Findings -m "The preview serves the site at /, but production uses /docs/."
lorebin edit ID --replace "Next step" -m "Serve the preview at /docs/ and follow the install link."
lorebin show ID
```

Check that the summary gives the next reader enough to continue. Include the full task ID, next action and any blockers in the handoff. Keep `.lorebin/cache/` out of Git.
