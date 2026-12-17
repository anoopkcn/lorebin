# Switch to the typed record format

The new design changes Markdown record types and the local registry. Back up the entire `.lorebin/` directory, including untracked files, and the registry before switching. Stop writers in every checkout. Use a fresh absolute `XDG_DATA_HOME` to test this branch separately from your installed release.

## Update commands and scripts

| Previous command | Current command |
| --- | --- |
| `why PATH:LINE` or `why --file PATH --line LINE` | `recall --line PATH:LINE` |
| `why COMMIT` | `review --commit COMMIT` |
| `why --diff` or `why --staged` | `review` or `review --staged` |
| `similar TITLE` or `similar --id ID` | `search --similar TITLE` or `search --similar --id ID` |
| `show --stale` | `verify --stale` |
| `remember --type work TITLE` | `add TITLE` |
| `edit ID --status closed` | `done ID` |
| `edit ID --status open` | `edit ID --reopen` |
| `skill show TOPIC` | `skill show` |

Run `lorebin skill setup` again to replace the old instructions with the complete guide. Use `--project` for a project installation. Setup leaves edited files alone unless you pass `--force`.

The `new`, `ls` and `todo` commands and `list --current` option have been removed. Use `list` for current records and `resume` for unfinished work.

When creating a decision from a pending suggestion, pass `--type decision` to `suggestion accept` after reviewing the choice. A missing type exits with code 2. For any suggestion, pass the type you intended to accept. A mismatch exits with code 4 before the write. A completed acceptance still returns the same record ID when retried.

Use `explain ID` to follow links between records. For line and Git lookups, read `.result.matches[].passages[0]` in JSON. The default budget for quoted passages is 2,400 bytes. Use `--max-bytes` to adjust it. A commit review leaves `check` null because current conditions do not describe the historical commit.

Run any other edits before `done`. It clears the next step, including subsections, and appends an optional `-m` message to the resolution.

## Convert a checkout

For records with 12-character IDs, edit only the `TYPE` property below each title in `.lorebin/records/ID/RECORD.md`.

| Previous header | Current header |
| --- | --- |
| `- TYPE: task` | `- TYPE: work` |
| `- TYPE: note` | `- TYPE: finding` |
| `- TYPE: decision` | `- TYPE: decision` |

Keep IDs, timestamps, links, slugs, attachments and body text in place. Preserve `STATUS: OPEN` or `STATUS: CLOSED` on work. A subject and conditions are optional. Add them to decisions that should participate in `resolve`. A scoped exception uses `OVERRIDES`. A permanent replacement uses `SUPERSEDES` with the same type, subject and conditions.

```sh
lorebin sync
lorebin doctor
lorebin list --all --json
```

Compare the IDs and counts with the original checkout. Commit converted Markdown together so everyone sees the same format. Leave the rebuilt `.lorebin/cache/` out of Git. Projects with date-based IDs require a separate migration.

## Keep the local registry separate

The registry holds suggestion history, checkout preferences, connections and acceptance policies. It lives in `lorebin/registry.sqlite` under `XDG_DATA_HOME`, or under `$HOME/.local/share` on macOS and Linux and `%LOCALAPPDATA%` on Windows by default. Back up the database and any SQLite sidecar files together.

Opening a version 7 registry with this build upgrades it to version 8 and updates suggestion kinds and duplicate detection. Earlier registry versions are unsupported. To keep using both binaries, give each one a separate data directory. A fresh registry has its own settings and inbox.

To roll back, stop Lorebin and restore both the checkout and registry from the same backup. `sync` rebuilds the project index from Markdown. It cannot restore inbox data.
