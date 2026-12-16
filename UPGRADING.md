# Upgrade a Lorebin project

Back up the project and the local registry before switching binaries. Projects created with `v0.7.2`, `v0.7.5` and `v0.9.0` kept their record IDs, links and attachments in the [upgrade tests](CONTRIBUTING.md#test-an-upgrade).

**If your IDs start with a date, keep using the previous binary.** Projects such as those created by `v0.4.6` need an explicit migration. A directory named `20261212-aaaaaaaaaa` is one example. Renaming directories alone would break links, source references and pending suggestions. Lorebin has no automatic converter for these IDs. The `project upgrade` command only assigns a missing project ID.

## Before switching binaries

Keep the previous binary. Stop writers in every checkout that shares the registry. Save private copies of both locations below. Even a command like `project list` can upgrade the registry.

| Location | What to keep |
|---|---|
| Each checkout's `.lorebin/` | Save `id`, `forked-from` and `connections` when present, plus all of `records/`. Include uncommitted and untracked files. Lorebin can rebuild `cache/index.sqlite` from the Markdown. |
| The user's `lorebin/registry.sqlite` | Save the registry with its SQLite sidecar files while Lorebin is stopped, or use SQLite's backup command. This database holds checkout preferences, enabled connections, scope, acceptance policy, suggestions, labels and review history. Git and `sync` cannot recover it. |

An absolute `XDG_DATA_HOME` selects the registry's parent data directory. Otherwise Lorebin uses `~/.local/share` on macOS and Linux or `%LOCALAPPDATA%` on Windows. The registry covers multiple projects. Keep its backup outside the repository.

Use the old binary to save the output of `lorebin list --all --json`. Also save a local search result, a replaced decision, your pending suggestions and each checkout's scope and acceptance policy.

To rehearse the upgrade, copy the project and set `XDG_DATA_HOME` to the absolute path of a private copy of the data directory. A copied checkout has a new identity even when it keeps the original project ID. Its scope and acceptance policy can differ from the original.

## Check the upgrade

Run these commands from the project root with the new binary. Compare the full IDs and content with the saved results.

```sh
lorebin sync
lorebin doctor
lorebin list --all --json
```

Once the records pass those checks, verify the inbox and checkout settings. If the project has no ID, `lorebin project upgrade` assigns one.

```sh
lorebin suggestion list --all --json
lorebin project scope
lorebin project acceptance
```

Repeat your local search. Check a replacement with `lorebin show ID --json` and a pending review with `lorebin suggestion history ID --json`. Open the linked attachments.

Each `.lorebin/records/ID/RECORD.md` takes its 12-character ID from the directory name. A project ID starts with `p-` followed by 16 characters. A suggestion ID starts with `s-` followed by 12. Keep full IDs in stored references. Slugs can change and short prefixes can become ambiguous.

Preserve `DEPENDS-ON`, `SOURCE`, `SUPERSEDES`, `ORIGIN` and `SUGGESTION` when moving records. A qualified reference uses `PROJECT_ID/RECORD_ID`. Copy attachments beside `RECORD.md` so relative links still work. Keep the original creation times because they determine the default list order.

## Update scripts

The layout and labels in `lorebin show` have changed. Use `--json` in scripts and check the exit code before interpreting the result. Run these commands with `lorebin`.

| Operation | Current command |
|---|---|
| Create a local proposal or send one to a connected project | `suggestion new TITLE` or `suggestion send PROJECT TITLE --source ID -m TEXT` |
| List pending incoming items and sent items together | `suggestion list` |
| Read a proposal, its history or related work | `show ID --full`, `suggestion history ID` or `similar --id ID` |
| Change labels or add a private review | `suggestion edit ID` with label options or `suggestion review ID -m TEXT` |
| Ask for changes or send a follow-up | `suggestion request ID -m TEXT` or `suggestion reply ID -m TEXT` |
| Finish a review or withdraw a submission | `suggestion accept ID`, `suggestion dismiss ID` or `suggestion withdraw ID` |

The combined list includes sent items in all states. A local proposal appears once. Use `--all` to include completed incoming items. Compare `sender` and `recipient` with the project ID to distinguish directions. For record searches and lists, use `--status` only with tasks.

The JSON envelope has a numeric `version` and a command-specific `result`. These releases use version `1`. Readers should ignore unfamiliar fields, validate the fields they use and stop on a missing or unsupported envelope version. A missing optional field can mean the producing binary predates it. For example, `show --full` can include `checks` and a decision can include `conflicts_with`. For `superseded_by`, an empty array means no replacements and `null` means the check failed.

Read record lists from `.result`, full records from `.result.record` and `.result.text`, and search results from `.result.matches`. A passage's `line` starts at 1 and refers to the returned record revision. Sync and repeat the search if the file changed. Use `.result.record.revision` from `show` with `edit --revision` to guard an update.

Exit codes distinguish success (`0`), runtime errors (`1`), invalid input or failed checks (`2`), missing items (`3`), conflicts (`4`) and stale revisions (`5`). A failing `doctor --json` can still return a list of problems. After a stale revision, read the record again before retrying.

## Recover after a failure

- **Invalid Markdown.** Restore the affected `RECORD.md` from the backup or history. Keep its original title, `TYPE` and `CREATED` timestamp. Tasks require `STATUS: OPEN` or `STATUS: CLOSED`. Use UTC timestamps such as `2026-12-13T04:12:08.321Z`. Missing `UPDATED` defaults to `CREATED` until the next edit. Preserve unfamiliar properties, unrelated sections and files beside the record. Run `lorebin sync` and `lorebin doctor` again.
- **Unusable search index.** Run `lorebin sync`. Lorebin rebuilds an incompatible index, including its text search tables. Run it again after external edits or a Git checkout. The read-only `query` command requires an existing index. Check column names with `lorebin query 'PRAGMA table_info(records)'` before relying on its SQL schema.
- **Unsupported registry or date-based IDs.** Leave the database and record directories in place. Use a binary that understands their formats. If you need to roll back after writes, stop Lorebin, save the failed state separately and restore the matching project and registry backups together. Preserve newer work before restoring a shared database. Recheck the old record list and pending reviews with the previous binary.
