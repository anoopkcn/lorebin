# Write and maintain records

## Find the right record

Search by symptom or file and inspect matches with `lorebin show ID --brief`. `lorebin list` shows open tasks. Add `--current` to include current notes and decisions. For recent activity, including closed tasks, use `lorebin list --all --updated -n 10`. For recent notes on a file, use `lorebin list --updated --type note --file PATH`.

`lorebin new --check TITLE` checks this checkout and the shared inbox. Exit code `4` means nothing was saved. Inspect matches with `lorebin show ID`. Update the same record or retry without `--check` for distinct work. Use `lorebin similar TITLE --file PATH` across projects or worktrees.

## Create a record

Keep the full 12-character ID from `lorebin new`. Prefixes can become ambiguous. Suggestion IDs start with `s-` and project IDs start with `p-`. Use project-relative paths and keep secrets out of records and suggestions.

```sh
lorebin new --check "Fix the install link" --file README.md -m "The install link returns 404 on the published site."
```

Preserve `CREATED`. Lorebin maintains `UPDATED` on edits. For `missing CREATED`, restore the original UTC timestamp in `RECORD.md` using milliseconds, such as `- CREATED: 2026-12-13T04:12:08.321Z`. Run `lorebin sync ID` with the full ID.

- Record failed approaches in `Attempts`, evidence in `Findings` and the confirmed explanation in `Cause`. Use `--source ID` for follow-ups and `--depends-on ID` for prerequisites.
- Give each reusable finding a searchable title. Use `lorebin new --check TITLE --type note --file PATH --stdin`. Link an existing task with `--source ID`. Explain the symptom, cause and how to repeat the check. For benchmarks, include the workload, baseline, result and any regressions. Distinguish measurements from suspected causes.
- Use `--type decision` for approved choices. Explain reasons and trade-offs. Propose changes in a task or note with `--source ID`.

## Update or close a task

Read sections before using `--replace` or `--clear`. Both affect subsections too. For concurrent edits, pass `.result.record.revision` from `lorebin show ID --full --json` to `edit ID --revision HASH`. Reconcile changes before retrying.

Describe the fix in `Resolution`. Record checks, results and gaps in `Verification`. Add affected paths with `--add-file PATH`. Set `--verified YYYY-MM-DD` only after checking, using the UTC date.

```sh
lorebin edit ID --clear "Next step" --status closed
```

A successful write prints the ID. Check the summary when preparing a handoff or when the outcome is uncertain.

## Maintain notes and decisions

Correct stale notes when you encounter them during a change. Leave unrelated records alone. For an approved replacement, use `lorebin new TITLE --type decision --supersedes ID` or the equivalent for a note. Both records must have the same type. Use `list --all` for history and follow the replacement IDs in `show ID`.

Remove records only when authorized. Preview with `lorebin remove ID --dry-run --json`. Review references and attachments. Check other projects and checkouts separately. Preserve useful history. Use the preview's full ID and `.result.revision` with `lorebin remove ID --revision HASH`. If blocked, report the reason. Never discard references or attachments to bypass a check.
