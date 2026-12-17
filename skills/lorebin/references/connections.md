# Search across projects and share findings

## Choose where to search

Check the default with `lorebin project scope` when needed. The `connected` scope adds direct connections to this checkout. Use `--local` for this checkout alone.

```sh
lorebin search --brief "interpreter cache" --local
lorebin search --brief "interpreter cache" --connected --depth 2
lorebin search --brief "interpreter cache" --project zenv
```

The second search follows connections two hops away. Use `PROJECT/ID` for external matches. If records changed outside Lorebin, run `lorebin --root DIR sync` in each affected checkout.

Use `lorebin search --similar TITLE --file PATH` for a wider duplicate check. By default it checks this project's registered worktrees and shared inbox, plus direct connections when the scope is `connected`. Use `--worktrees` to omit connections or `--local` for this checkout and the shared inbox. Check warnings about skipped locations before ruling out a match. If revisions differ, use `lorebin --root DIR show ID --full` to compare branches.

## Cite another project

Find slugs and full project IDs with `lorebin project list`. If two checkouts share a directory name, use the displayed slug with the parent directory or the full ID. A slug selects a project. Use `--root DIR` to choose a particular checkout.

```sh
lorebin show zenv/cache-fix --full
lorebin suggestion new --check "Check our interpreter cache" --source zenv/cache-fix
```

The suggestion stays local. Lorebin resolves both slugs to full IDs for the link. Use full IDs in handoffs.

## Send an authorized suggestion

Share only what the user authorized. Check `lorebin project connections` and use an enabled direct connection for `PROJECT`. A suggested connection alone cannot receive submissions. Use a local record for `ID`. Explain the finding and how to check it without access to the source project. Omit secrets.

```sh
lorebin suggestion send PROJECT "Check the interpreter after a cache hit" --source ID --stdin <<'EOF'
Our CI restored a Python 3.11 environment for a 3.12 job. Both builds use only the lockfile as a cache key. Populate the cache on 3.11, rerun on 3.12 with the same lockfile and check the Python version.
EOF
```

Check `lorebin suggestion list` and `lorebin suggestion history ID` for replies. Use the suggestion ID. With authorization, send a follow-up with `lorebin suggestion reply ID -m TEXT` or retract a pending submission with `lorebin suggestion withdraw ID`.
