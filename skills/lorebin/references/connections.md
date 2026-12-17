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
lorebin add "Check our interpreter cache" --suggest --check --source zenv/cache-fix
```

The proposal stays in this project's inbox. Lorebin resolves both slugs to full IDs. The cited project receives nothing.

## Send an authorized suggestion

Share only what the user authorized. Choose an enabled direct connection from `lorebin project connections`. Supply one local source and a message. Specify the intended type. Explain how to check the proposal without access to the source project. Omit secrets.

```sh
lorebin suggestion send PROJECT "Check the interpreter after a cache hit" --type work --source ID --stdin <<'EOF'
Our CI restored a Python 3.11 environment for a 3.12 job. Both builds use only the lockfile as a cache key. Populate the cache on 3.11, rerun on 3.12 with the same lockfile and check the Python version.
EOF
```

Check `lorebin list --outbox` for requests and `lorebin list --outbox --all` for outcomes. Use the same suggestion ID in both projects with `lorebin suggestion history ID`. Private reviews stay with the recipient. With authorization, follow up with `lorebin suggestion reply ID -m TEXT` or retract a pending submission with `lorebin suggestion withdraw ID`.
