# Write and maintain records

## Find the right record

Search by symptom or file. Inspect matches with `lorebin show ID --brief`. Use `lorebin list --current` for current records.

Use `lorebin why PATH:LINE` or `lorebin why COMMIT`. Before committing, use `lorebin why --staged`. Use `--diff` for unstaged edits. Check skipped changes. Text matches alone cannot establish intent.

`lorebin new --check TITLE` checks this checkout and the shared inbox. Exit code `4` means nothing was saved. Inspect matches with `lorebin show ID`. Update the same record or retry without `--check` for distinct work. Use `lorebin similar TITLE --file PATH` across projects or worktrees.

## Create a record

Keep full record IDs. Short forms can become ambiguous. Suggestion IDs start with `s-` and project IDs start with `p-`. Use project-relative paths and keep secrets out of records and suggestions.

```sh
lorebin new --check "Fix the install link" --file README.md -m "The install link returns 404 on the published site."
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

Before creating a decision, run `lorebin list --type decision` and read related records with `lorebin show ID --full`. Compare what each requires under the same conditions, even when the wording differs. If they conflict, report the IDs and explain the contradiction. Wait for maintainer approval before replacing any decision.

Correct stale notes. Replacements must keep the original type. Repeat `--supersedes ID` for each record replaced. After merges, run `lorebin doctor` to find competing replacements.

Remove records only when authorized. Preview with `lorebin remove ID --dry-run --json`. Review references and attachments. Check other projects and checkouts separately. Use the preview's full ID and `.result.revision` with `lorebin remove ID --revision HASH`. If blocked, report the reason. Never discard references or attachments to bypass a check.
