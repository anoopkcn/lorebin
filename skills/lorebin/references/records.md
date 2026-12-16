# Write and maintain records

## Find the right record

Run `lorebin sync` after external edits. Search by symptom or file. Inspect likely matches with `lorebin show ID --brief`. Use `lorebin show ID` for handoffs.

`lorebin why PATH:LINE` or `lorebin why COMMIT` shows Git links and possible text matches. Read the passage. Stop if it explains nothing. Review staged and unstaged changes separately. Check skips and recheck affected inputs.

`lorebin new --check TITLE` checks this checkout and inbox. Exit `4` saves nothing. Inspect matches with `lorebin show ID`. Update existing work or omit `--check` for distinct work. Use `lorebin similar TITLE --file PATH` across projects or worktrees.

## Create a record

Keep full IDs to avoid ambiguity. Suggestion IDs start with `s-` and project IDs with `p-`. Omit secrets.

Use project-relative paths in `FILES` and `--file`. For GitHub, link project files from the repository root in record bodies. Link attachments beside `RECORD.md` by filename.

```sh
lorebin new --check "Update setup" --file docs/guide.md -m "Revise [setup](/docs/guide.md#setup)."
```

Preserve `CREATED`. Lorebin maintains `UPDATED` on edits. For `missing CREATED`, restore the original UTC timestamp in `RECORD.md` using milliseconds, such as `- CREATED: 2026-12-13T04:12:08.321Z`. Run `lorebin sync ID` with the full ID.

- Record failed approaches in `Attempts`, evidence in `Findings` and the confirmed explanation in `Cause`. Use `--source ID` for follow-ups and `--depends-on ID` for prerequisites.
- Give each reusable finding a searchable title. Use `lorebin new --check TITLE --type note --file PATH --stdin`. Link an existing task with `--source ID`. Explain the symptom, cause and how to repeat the check. For benchmarks, include the workload, baseline, result and any regressions. Distinguish measurements from suspected causes.
- Record approved choices and trade-offs with `--type decision`. Describe proposals in a task or note with `--source ID`.

## Update or close a task

Read sections before using `--replace` or `--clear`. Both affect subsections too. For concurrent edits, pass `.result.record.revision` from `lorebin show ID --full --json` to `edit ID --revision HASH`. Reconcile changes before retrying.

Describe the fix in `Resolution` and checks, results and gaps in `Verification`. Add paths with `--add-file PATH`. After checking, use `--verified YYYY-MM-DD` for the UTC date or `--verified now` for current conditions.

```sh
lorebin edit ID --clear "Next step" --status closed
```

Check the summary before a handoff.

## Maintain notes and decisions

Before recording a decision, run `lorebin list --type decision` and inspect related choices with `lorebin show ID --full`. Compare requirements under identical conditions. Report conflicting IDs and explain the contradiction. Get maintainer approval before replacing any decision.

Correct stale notes. Replacements must keep the original type. Repeat `--supersedes ID` for each record replaced. After merges, run `lorebin doctor` to find competing replacements.

Remove records only when authorized. Preview with `lorebin remove ID --dry-run --json`. Review references and attachments. Check other projects and checkouts separately. Use the preview's full ID and `.result.revision` with `lorebin remove ID --revision HASH`. If blocked, report the reason. Never discard references or attachments to bypass a check.
