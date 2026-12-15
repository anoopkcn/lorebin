# Write and maintain records

## Find the right record

Search for the symptom in the words someone would use before knowing the cause. Include a related file if you know one.

```sh
lorebin search --local "404 install link" --file README.md
lorebin similar "Fix the install link" --file README.md
```

Search includes closed tasks. Similarity checks also cover pending inbox suggestions and registered worktrees. Check warnings about skipped projects or checkouts before assuming there is no match.

Read likely matches with `lorebin show ID --full`. A shared file alone doesn't establish that two tasks cover the same problem. For a match in another worktree, use `lorebin --root DIR show ID --full` and check which branch contains the fix. Reuse the same ID across sessions. Keep a local problem separate from a related task in another project and cite that record with `--source PROJECT/ID`.

## Create a record

Keep the full 12-character record ID printed by `lorebin new`. A short prefix can become ambiguous. Suggestion IDs start with `s-` and project IDs start with `p-`. Use project-relative paths and keep secrets out of records and suggestions.

```sh
task=$(lorebin new "Fix the install link" --file README.md)
lorebin edit "$task" --append Symptoms -m "The install link returns 404 on the published site."
lorebin show "$task" --full
```

Every record requires exactly one `CREATED` timestamp. `lorebin new` sets it automatically. If you write the file by hand, include a UTC timestamp with milliseconds, such as `- CREATED: 2026-12-13T04:12:08.321Z`. Preserve it when updating `VERIFIED`. If Lorebin reports `missing CREATED`, restore the original timestamp in `RECORD.md` and run `lorebin sync ID` with the full record ID.

- For a task, record failed approaches in `Attempts`, evidence in `Findings` and the confirmed explanation in `Cause`. Link independent follow-ups with `--source ID`. Use `--depends-on ID` for a prerequisite that must close first.
- For a reusable check, write a note with `lorebin new TITLE --type note --source ID --stdin`. Explain when to use it and how to verify the result.
- For an approved choice, use `--type decision` and explain the reasons, alternatives and trade-offs. Keep proposals in tasks or notes. Reserve `--supersedes ID` for approved replacements of a note or decision of the same type.

## Update or close a task

Read the section before changing it. Both `--replace` and `--clear` affect the entire section, including subsections. Preserve unrelated text. If edits might overlap, read `lorebin show ID --full --json` and pass the revision from `.result.record.revision` to `edit ID --revision HASH`. If it changed, reread and reconcile the edits before retrying.

Describe the fix in `Resolution`. In `Verification`, record the checks, results and remaining gaps. Set `--verified YYYY-MM-DD` to the UTC date of the checks only when you perform them. Clear obsolete instructions when closing.

```sh
lorebin edit ID --clear "Next step" --status closed
lorebin show ID
lorebin doctor
```

Confirm the summary shows the resolution and closed status. Check any broken links, unresolved dependencies or stale instructions that `doctor` reports.
