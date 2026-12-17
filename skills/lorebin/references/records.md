# Write and maintain records

## Find the right record

Run `lorebin sync` after external edits. Use `recall QUERY`, `recall --file PATH` or `recall --subject PATH`. Follow replacements. Use `resume ID` for handoffs. Trace Git links with `recall --line PATH:LINE` or `review --commit COMMIT`.

`remember --check TITLE` checks this checkout and the active inbox. Exit `4` saves nothing. Inspect matches with `show ID`. Use `search --similar TITLE --file PATH` across projects. Compare measurements before reuse.

## Create a record

Keep full IDs. Suggestions start with `s-` and projects with `p-`. Omit secrets.

Use project-relative paths in `FILES` and `--file`. For GitHub, link project files from the repository root in record bodies. Link attachments beside `RECORD.md` by filename.

```sh
lorebin add --check "Update setup" --file docs/guide.md --next "Revise [setup](/docs/guide.md#setup)."
```

Preserve `CREATED`. Lorebin maintains `UPDATED` on edits. For `missing CREATED`, restore the original UTC timestamp in `RECORD.md` using milliseconds, such as `- CREATED: 2026-12-13T04:12:08.321Z`. Run `lorebin sync ID` with the full ID.

- After reading the output, save `remember TITLE --command TEXT --metric ticks=345 --metric rejected=0`. Either flag implies `--type observation`. Lorebin never runs the command. Omit raw logs.

- Use `remember TITLE --based-on ID --evidence TEXT` for a finding. Record limits with `--scope` and retest criteria with `--recheck`.

- Record approved choices with `--type decision --value TEXT --rationale TEXT`. Add `--suggest` to propose a choice without changing `resolve`. Use `--recheck` for reconsideration criteria. Cite evidence with `--based-on ID` and rules with `--constrained-by ID`. Create rules with `--type constraint --value TEXT`.

- Open work with `add TITLE --next TEXT`. Cite prerequisites with `--depends-on ID`. Propose work with `add --suggest TITLE`.

Group records with `--subject sender.batch_size`. Repeat `--when KEY=VALUE` for exact conditions. Check `resolve SUBJECT --when KEY=VALUE`. Missing context can yield `unknown`. Report conflicts. Use `explain ID` for reasons and `--reverse` for consequences.

## Update or close a task

Read sections before `--replace` or `--clear`. Both affect subsections. For concurrent edits, pass `.result.record.revision` from `show ID --full --json` to `edit ID --revision HASH`. Reconcile changes before retrying.

Describe the fix in `Resolution` and checks, results and gaps in `Verification`. Add paths with `--add-file PATH`. After checking, use `--verified YYYY-MM-DD` for the UTC date or `--verified now` for current conditions.

```sh
lorebin done ID -m "Fixed the setup path."
```

`done` appends the resolution and removes all `Next step` sections and their subsections. Use `edit ID --reopen` to reopen work. Check the summary before a handoff.

## Maintain decisions

Get maintainer approval before replacing decisions. Use `--overrides ID` for an exception on the same subject that adds conditions. Use `--supersedes ID` for a replacement with identical type, subject and conditions. Repeat it for each record replaced. Run `lorebin doctor` after merges.

Remove records only when authorized. Preview with `lorebin remove ID --dry-run --json`. Review references and attachments. Check other projects and checkouts separately. Use the preview's full ID and `.result.revision` with `lorebin remove ID --revision HASH`. If blocked, report the reason. Never discard references or attachments to bypass a check.
