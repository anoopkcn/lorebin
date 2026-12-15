# Resume or hand off a task

## Resume work

Start with `lorebin show ID`. Use `--full` if the summary omits needed evidence or `lorebin ref ID` if you need incoming references.

Compare the objective, unresolved dependencies and proposed next step with the user's request. If asked for a summary, report the next step without taking it. Leave records and suggestions untouched during read-only work.

Check changes to paths listed in `FILES` before relying on old verification. Git warnings cover commits after the UTC day in `VERIFIED`. Check same-day commits and uncommitted changes separately. Without Git history, file modification dates give only an approximate warning.

## Leave work for someone else

Keep the task open. Explain what you established, which approaches failed, what remains uncertain and what blocks progress. The summary uses the last nonempty `Attempts`, `Findings`, `Progress` or `Resolution` section in file order. Appending to an earlier section can leave an older conclusion in the summary.

Record how you verified the findings, under what conditions and what remains unchecked. Set `--verified YYYY-MM-DD` to the UTC date of the checks. Update it only when you repeat them.

Leave one concrete action in `Next step`. Read the existing section before replacing it because replacement also removes subsections.

```sh
lorebin edit ID --append Findings -m "The preview serves the site at /, but production uses /docs/."
lorebin edit ID --replace "Next step" -m "Serve the preview at /docs/ and follow the install link."
lorebin show ID
```

Check that the summary gives the next reader enough to continue. Include the full task ID, next action and any blockers in the handoff. Keep `.lorebin/cache/` out of Git.
