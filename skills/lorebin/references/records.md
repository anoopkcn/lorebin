# Write and maintain records

## Find the right record

Search by symptom and file. Use the words someone would use before knowing the cause.

```sh
lorebin search --local "404 install link" --file README.md
lorebin similar "Fix the install link" --file README.md
```

Search includes closed tasks. Similarity checks cover pending suggestions and registered worktrees. Check for skipped checkouts.

Read matches with `lorebin show ID --full`. Confirm the same problem before reusing a task. For another worktree, use `lorebin --root DIR show ID --full` and check the branch. Cite related work in another project with `--source PROJECT/ID`.

## Create a record

Keep the full 12-character ID from `lorebin new`. Prefixes can become ambiguous. Suggestion IDs start with `s-` and project IDs start with `p-`. Use project-relative paths and keep secrets out of records and suggestions.

```sh
task=$(lorebin new "Fix the install link" --file README.md)
lorebin edit "$task" --append Symptoms -m "The install link returns 404 on the published site."
lorebin show "$task" --full
```

Preserve the single `CREATED` timestamp set by `lorebin new`. Handwritten records require UTC with milliseconds, such as `- CREATED: 2026-12-13T04:12:08.321Z`. For `missing CREATED`, restore the original timestamp in `RECORD.md` and run `lorebin sync ID` with the full ID.

- Record failed approaches in `Attempts`, evidence in `Findings` and the confirmed explanation in `Cause`. Use `--source ID` for follow-ups and `--depends-on ID` for prerequisites.
- Write reusable checks with `lorebin new TITLE --type note --source ID --stdin`. Explain how to verify the result. Include relevant files with `--file PATH`.
- Use `--type decision` for approved choices. Explain reasons and trade-offs. Propose changes in a task or note with `--source ID`.

## Update or close a task

Read sections before using `--replace` or `--clear`. Both affect subsections too. For concurrent edits, pass `.result.record.revision` from `lorebin show ID --full --json` to `edit ID --revision HASH`. Reconcile changes before retrying.

Describe the fix in `Resolution`. Record checks, results and gaps in `Verification`. Set `--verified YYYY-MM-DD` only after checking, using the UTC date.

```sh
lorebin edit ID --clear "Next step" --status closed
lorebin show ID
lorebin doctor
```

Confirm the resolution and closed status. Check any issues reported by `doctor`.

## Maintain notes and decisions

Before finishing, search for the old behavior and run `lorebin search --local --file PATH` for affected files. Check guidance against the implementation. Correct stale notes. For an approved replacement, use `lorebin new TITLE --type decision --supersedes ID` or the equivalent for a note. Both records must have the same type. Use `list --all` for history and follow the replacement IDs in `show ID`.

Remove records only when authorized. Preview with `lorebin remove ID --dry-run --json`. Review references and attachments. Check other projects and checkouts separately. Preserve useful history. Use the preview's full ID and `.result.revision` with `lorebin remove ID --revision HASH`. If blocked, report the reason. Never discard references or attachments to bypass a check.
