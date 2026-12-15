# Search across projects and share findings

## Choose where to search

Check `lorebin project scope` for this checkout's default. With `connected`, search includes this checkout and its enabled direct connections. With `local`, it stays in this checkout. Flags override the default for one search.

```sh
lorebin search "interpreter cache" --local
lorebin search "interpreter cache" --connected --depth 2
lorebin search "interpreter cache" --project zenv
```

The second search follows connections two hops away. Check each match's project and checkout. If records changed outside Lorebin, run `lorebin --root DIR sync` in each affected checkout.

Use `lorebin similar TITLE --file PATH` to check for duplicates. By default it checks this project's registered worktrees and shared inbox, plus direct connections when the scope is `connected`. Use `--worktrees` to omit connections or `--local` for this checkout and the shared inbox. Check warnings about skipped locations before ruling out a match. If revisions differ, use `lorebin --root DIR show ID --full` to compare branches.

## Cite another project

Find slugs and full project IDs with `lorebin project list`. If two checkouts share a directory name, use the displayed slug with the parent directory or the full ID. A slug selects a project. Use `--root DIR` to choose a particular checkout.

```sh
lorebin show zenv/cache-fix --full
lorebin new "Check our interpreter cache" --inbox --source zenv/cache-fix
```

The suggestion stays local. Lorebin resolves both slugs to full IDs for the link. Use full IDs in handoffs.

## Send an authorized suggestion

Share only what the user authorized. Check `lorebin project connections` and use an enabled direct connection for `PROJECT`. A suggested connection alone cannot receive submissions. Use a local record for `ID`. Explain the finding and how to check it without access to the source project. Omit secrets.

```sh
lorebin new "Check the interpreter after a cache hit" --outbox PROJECT --source ID --stdin <<'EOF'
Our CI restored a Python 3.11 environment for a 3.12 job. Both builds use only the lockfile as a cache key. Populate the cache on 3.11, rerun on 3.12 with the same lockfile and check the Python version.
EOF
```

Check `lorebin list --outbox` and `lorebin show ID --history` for replies using the suggestion ID. Both `lorebin review ID -m TEXT` and `lorebin edit ID --append SECTION -m TEXT` on a pending outbox suggestion send the text to the recipient. Use `lorebin withdraw ID` to retract a pending submission when authorized.
