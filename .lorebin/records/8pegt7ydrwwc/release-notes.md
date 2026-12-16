# Lorebin 0.12.0

You can trace a line of code to the investigation behind it, review a change before committing and see which checks to repeat after an upgrade. If you have scripts that manage suggestions, update them before switching binaries.

## Find the evidence behind a change

Run `lorebin why PATH:LINE` or `lorebin why COMMIT` from the project root. When a commit subject starts with a full task ID and a colon, Lorebin follows the link to the task. It also looks for passages that match names in the code. Read the passage before relying on a text match. Common words can lead to unrelated records.

Use `lorebin why --staged` to review the next commit and `lorebin why --diff` to review unstaged edits to tracked files. Both commands check removed and added lines and report skipped changes.

## Decide what to retest

After repeating a check, record its result and use `lorebin edit ID --verified now` to capture the conditions. Add `--input PATH`, `--tool NAME=VERSION` or `--dependency NAME=VERSION` to identify what matters. Supply current versions to `lorebin show --stale` to find affected records. Run `lorebin show ID --evidence` to inspect the comparison. A missing baseline can leave a condition unknown without producing a warning.

## Update scripts

| Previous command | Current command |
|---|---|
| `lorebin new TITLE --inbox` | `lorebin suggestion new TITLE` |
| `lorebin list --inbox` or `lorebin list --outbox` | `lorebin suggestion list` |
| `lorebin show ID --history` | `lorebin suggestion history ID` |
| `lorebin show ID --similar` | `lorebin similar --id ID` |

The combined list includes active incoming proposals and all sent proposals. Local proposals appear once. Check the sender and recipient if you need one direction. Use `lorebin help suggestion` for the other review commands.

The text layout of `show` changed. Use `--json` for scripts. The envelope version remains 1. Readers should tolerate additional fields such as `checks` and `conflicts_with`. Run `lorebin doctor` to find decisions with competing replacements.

## Upgrade and recovery

Keep the previous binary. Stop writers and back up every affected checkout's `.lorebin/` directory and the shared registry with its SQLite sidecar files. Git alone cannot recover pending proposals or review history. Projects with date-based IDs still need the old binary. Do not rename their directories or use `project upgrade` to convert them.

After upgrading, run `lorebin sync` and `lorebin doctor`. Compare the record IDs, attachments, search results and pending reviews with your backup. If you need to roll back, stop writers, save any new work separately and restore the matching project and registry backups together. Recheck the results with the previous binary. See the [upgrade guide](../../../UPGRADING.md) for registry locations and recovery steps.

## Safer TODO conversion

`lorebin todo --apply` now stops before changing files or creating tasks if a matching path cannot be stored as one `FILES` entry. Earlier builds could save a truncated path when a filename contained a newline. Use `lorebin todo --json` to see the full path. Rename the file or select another with `--file PATH`. Existing records are unchanged.
