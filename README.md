# Lorebin

Lorebin is an offline command-line tool for tracking tasks, notes and decisions. It saves each record as a Markdown file in your project so you can edit it, share it through Git and search it later.

## Create your first task

If you don't have the `lorebin` command yet, [build Lorebin from source](#build-lorebin-from-source).

From your project directory, initialize Lorebin, create a task and list open tasks.

```sh
lorebin init
lorebin new "Fix broken links in the README" --file README.md
lorebin ls
```

`lorebin new` prints an ID. Here is how the task appears in `lorebin ls`.

```text
20261211-k7mx4p9q2v  Fix broken links in the README
```

To read the task, use its full ID or a short ID. In the examples below, **replace `k7mx` with the first four characters after the dash in your ID**. If several records match, use more characters.

```sh
lorebin show k7mx
```

## Pick up where you left off

Open `.lorebin/records/<ID>/RECORD.md` in your editor, using the full ID. Keep the title and properties at the top. Below them, write what you found and what to do next.

```markdown
# Fix broken links in the README

- TYPE: task
- STATUS: OPEN
- FILES: README.md

## Findings

The installation guide moved to `docs/install.md`.

## Next step

Update the link and check it in the rendered README.
```

Run `lorebin resume k7mx` to see your progress, verification results, unfinished dependencies and next step.

You can also write from the terminal. This command adds a verification result and creates the section if needed.

```sh
echo "The updated link opens the installation guide." | lorebin append k7mx --section Verification --stdin
```

Run `lorebin close k7mx` when you're done. Closed tasks stay searchable.

## Find past work

Use `lorebin ls` to browse records in ID order.

| What to list | Command |
|---|---|
| Open tasks, including blocked tasks | `lorebin ls` |
| Closed tasks | `lorebin ls -c` or `lorebin ls --closed` |
| All tasks, notes and decisions | `lorebin ls -a` or `lorebin ls --all` |
| Open and closed tasks only | `lorebin ls -a --type task` |
| Notes | `lorebin ls --type note` |
| Decisions | `lorebin ls --type decision` |

With `-a`, each row shows the task status (`OPEN` or `CLOSED`) or record type (`NOTE` or `DECISION`) between the ID and title.

`--type task` lists open tasks by default. Only tasks can be closed, so `-c` cannot be combined with `--type note` or `--type decision`.

Use `search` to find lines that match any of your words.

```sh
lorebin search "installation guide"
```

Use `context` to read relevant passages together. Give it a project-relative file path, a few words or both.

```sh
lorebin context --file README.md
lorebin context "broken links" --file README.md
```

Lorebin puts exact references and matching file paths ahead of text matches. Each result explains why it matched and points to the original Markdown file.

## Organize and share records

Use a note for reusable instructions and a decision to explain a choice. The `--source` option links a record to the work behind it.

```sh
lorebin new "How to check documentation links" --type note --source k7mx
lorebin new "Use relative links in project docs" --type decision
```

| To do this | Run this command |
|---|---|
| List tasks you can start now | `lorebin ready` |
| Record a task dependency | `lorebin new "Publish the docs" --depends-on k7mx` |
| Find records and source files that mention a task | `lorebin ref k7mx` |
| Check for broken links between records and dependency cycles | `lorebin doctor` |
| See all commands and options | `lorebin help` |

Use `--tag bug` to label a record. When a new decision replaces an old one, add `--supersedes ID` to `lorebin new`. Use full IDs in handwritten links and source comments such as `TASK(20261211-k7mx4p9q2v)`.

Commit `.lorebin/records/` and `.lorebin/.gitignore` to share your work. Put attachments beside `RECORD.md` and link to them with relative paths. Leave `.lorebin/cache/` out of Git.

You can run Lorebin from any subdirectory of your project. Use `lorebin --root ../other-project ls` to list tasks in another project.

## Turn a TODO comment into a task

Preview the comments in a source file first. The scanner can mistake examples or multiline strings for comments.

```sh
lorebin todo --file src/main.zig
```

To convert one comment, use its line number from the preview.

```sh
lorebin todo --file src/main.zig --line 42 --apply
```

**`lorebin todo --apply` without a file or line converts every recognized TODO in the project.** Lorebin creates each task before replacing `TODO` with `TASK(<ID>)`. If a source edit fails, check `lorebin ls` before retrying.

In a Git repository, `todo` and `ref` skip the files Git ignores, so private notes and generated code stay untouched. A file you name with `--file` is scanned even when Git ignores it. In either case, Lorebin skips directories named `.git`, `.lorebin`, `tasks`, `.zig-cache`, `zig-out` and `node_modules`.

## Use Lorebin in scripts

Add `--json` to any command. Standard output contains a JSON object with a schema `version` and a command-specific `result`. Diagnostics go to standard error.

To avoid overwriting someone else's edits, pass the revision you read to `append` or `close`. This example uses `jq` to extract it.

```sh
revision=$(lorebin show k7mx --json | jq -r .result.record.revision)
lorebin close k7mx --revision "$revision"
```

If the file changed, Lorebin rejects the write. Read the record again before retrying. For `todo --apply --file PATH`, use the source revision from the preview.

`context --max-bytes N` limits headings and passages to `N` bytes (default 8000). Within each record, passages that mention a search term get the budget first, and the kept passages stay in reading order. Lorebin reports how many passages it skipped. Metadata and formatting are outside this limit.

| Exit code | Meaning |
|---|---|
| `0` | Success |
| `1` | I/O, index or other runtime failure |
| `2` | Invalid arguments, malformed records or problems found by `doctor` |
| `3` | Missing project, path or record |
| `4` | Ambiguous ID or unresolved merge conflict |
| `5` | Stale revision |

## Build Lorebin from source

Use Zig 0.17.1 to build Lorebin. Zig downloads the SQLite source pinned in `build.zig.zon` on the first build and compiles it into Lorebin with FTS5 full-text search enabled. You can build and run Lorebin without installing SQLite.

Run these commands from the Lorebin repository to build the executable and make it available in your current shell.

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin version
```

For future sessions, copy `zig-out/bin/lorebin` to a directory on your `PATH`. To prepare for an offline build, run `zig build --fetch` while connected and keep the downloaded sources in `zig-pkg/`.

## Run the tests

The tests use a POSIX shell, `realpath` and `jq`. Run them from the Lorebin repository.

```sh
zig build test
```

You can also try the sample project without initializing a new one. The first result should be a closed task that explains why pinning a package version failed and how the team fixed it.

```sh
lorebin --root tests/zenv context "uv reinstalls torch" --file src/envbuild.zig
```
