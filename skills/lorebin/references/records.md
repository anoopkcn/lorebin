# Write and maintain records

## Find the right record

Reuse earlier results. Search by symptom or file when needed. Start with `lorebin search --brief "404 install link"` and inspect a likely match with `lorebin show ID --brief`. For matching passages, try `lorebin search "404 install link" --max-bytes 1000`. Widen the search if the evidence is incomplete.

Use `lorebin new --check TITLE` to check this checkout and the shared inbox during creation. If Lorebin reports possible duplicates and exits with code `4`, it saved nothing. Inspect the matches with `lorebin show ID`. Update an existing task for the same problem. For distinct work, retry without `--check`. Use `lorebin similar TITLE --file PATH` when other worktrees or projects matter.

## Create a record

Keep the full 12-character ID from `lorebin new`. Prefixes can become ambiguous. Suggestion IDs start with `s-` and project IDs start with `p-`. Use project-relative paths and keep secrets out of records and suggestions.

```sh
lorebin new --check "Fix the install link" --file README.md -m "The install link returns 404 on the published site."
```

Preserve the single `CREATED` timestamp set by `lorebin new`. Handwritten records require UTC with milliseconds, such as `- CREATED: 2026-12-13T04:12:08.321Z`. For `missing CREATED`, restore the original timestamp in `RECORD.md` and run `lorebin sync ID` with the full ID.

- Record failed approaches in `Attempts`, evidence in `Findings` and the confirmed explanation in `Cause`. Use `--source ID` for follow-ups and `--depends-on ID` for prerequisites.
- Write reusable checks with `lorebin new --check TITLE --type note --source ID --stdin`. Explain how to verify the result. Include relevant files with `--file PATH`.
- Use `--type decision` for approved choices. Explain reasons and trade-offs. Propose changes in a task or note with `--source ID`.

## Update or close a task

Read sections before using `--replace` or `--clear`. Both affect subsections too. For concurrent edits, pass `.result.record.revision` from `lorebin show ID --full --json` to `edit ID --revision HASH`. Reconcile changes before retrying.

Describe the fix in `Resolution`. Record checks, results and gaps in `Verification`. Set `--verified YYYY-MM-DD` only after checking, using the UTC date.

```sh
lorebin edit ID --clear "Next step" --status closed
```

A successful write prints the ID. Check the summary when preparing a handoff or when the outcome is uncertain.

## Maintain notes and decisions

Correct stale notes when you encounter them during a change. Leave unrelated records alone. For an approved replacement, use `lorebin new TITLE --type decision --supersedes ID` or the equivalent for a note. Both records must have the same type. Use `list --all` for history and follow the replacement IDs in `show ID`.

Remove records only when authorized. Preview with `lorebin remove ID --dry-run --json`. Review references and attachments. Check other projects and checkouts separately. Preserve useful history. Use the preview's full ID and `.result.revision` with `lorebin remove ID --revision HASH`. If blocked, report the reason. Never discard references or attachments to bypass a check.
