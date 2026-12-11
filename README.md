# Lorebin

Lorebin is an offline command-line tool for developers and coding agents who share tasks, notes and decisions in Git. Each record is a Markdown file that you can edit directly. Search includes closed work so you can find earlier attempts and the evidence behind a fix.

## Build and try the example

The build needs Zig and the SQLite development headers and library with FTS5 enabled. The tests also use a POSIX shell, `realpath` and `jq`. This project was tested with Zig 0.17.1 on macOS.

```sh
zig build
zig build test
zig-out/bin/lorebin --root tests/zenv context "uv reinstalls torch" --file src/envbuild.zig
```

The example finds the closed task `20261030-r3nw8v2bk5`. Its findings explain why pinning the version failed on JURECA. The resolution describes the metadata-only wheels. The result includes a path to the original record and a linked note.

## Start a project

Put `zig-out/bin` on your `PATH` or use the full path to the executable. Run these commands in the directory where you want to track work.

```sh
lorebin init
id=$(lorebin new "Check module versions" --file src/envbuild.zig --tag bug)
printf '%s\n' 'The package index lacks the module build.' |
    lorebin append "$id" --section Findings --stdin
printf '%s\n' 'Try a local wheel on JURECA.' |
    lorebin append "$id" --section 'Next step' --stdin
lorebin resume "$id"
lorebin new "Check the package index before pinning" --type note --source "$id"
lorebin close "$id"
lorebin search "module versions"
```

Lorebin uses the closest ancestor with a `.lorebin/` directory. Pass `--root DIR` to use only that directory. Initialization always uses the selected directory or the current directory. Lorebin ignores legacy `tasks/` directories.

Commit `.lorebin/records/` and any attachments you want to share. Initialization creates `.lorebin/.gitignore` to exclude `cache/` if the ignore file does not exist. If you have your own ignore file, make sure it excludes that directory.

## Write and link records

Each record lives at `.lorebin/records/<ID>/RECORD.md`. The ID combines the UTC creation date with ten random characters. Commands that take an ID also accept a unique prefix of its random suffix, such as `r3nw`. Use the full ID in Markdown and in source references such as `TASK(20261030-r3nw8v2bk5)`.

```markdown
# Check the package index before pinning

- TYPE: note
- SOURCE: 20261030-r3nw8v2bk5
- FILES: src/envbuild.zig
- TAGS: uv, modules
- VERIFIED: 2026-10-30

The package index did not offer the exact build supplied by EasyBuild.
```

Use a `#` title followed by a property list. The required `TYPE` is `task`, `note` or `decision`. Tasks also require `STATUS` and start as `OPEN`. Use `VERIFIED` for the date of the last check. Editing a record leaves that date alone.

You can repeat `--tag`, `--file`, `--depends-on`, `--source` and `--supersedes` when creating a record. Lorebin writes comma-separated values and expands abbreviated references to full IDs. Use project-relative paths for files.

| Command | What it does |
|---|---|
| `ls` | Lists open tasks. |
| `ready` | Lists open tasks whose `DEPENDS-ON` targets are all closed tasks. |
| `show ID` | Reads the Markdown and revision directly from disk. |
| `resume ID` | Shows the objective, latest progress, verification, unresolved dependencies and next step. |
| `append ID --section NAME --stdin` | Appends to the last matching heading or creates a new section. |
| `close ID` | Changes the task status to `CLOSED`. |
| `doctor` | Reports missing targets, invalid dependencies and dependency cycles. |
| `ref ID` | Lists incoming references in records and source files. |

For a handoff, use headings such as `## Findings`, `## Resolution`, `## Verification` and `## Next step`. A heading can include a date in parentheses. The last progress section in file order wins. The title serves as the objective unless you add an `Objective` section. Missing fields are explicit in text and use `null` in JSON.

## Search and retrieve evidence

`search QUERY` finds records matching any of the supplied terms and prints matching lines. `context [QUERY] [--file PATH]` ranks exact references and file matches ahead of text matches. It includes linked evidence and favors a replacement linked through `SUPERSEDES`. The default `--max-bytes 8000` counts heading and passage bytes. Result metadata and formatting are outside this budget. Lorebin omits whole passages and reports how many it skipped.

These commands refresh `.lorebin/cache/index.sqlite` from local record contents. Missing or corrupt indexes are rebuilt automatically. You can still use `show` if SQLite cannot write the cache. Attachments and source files stay out of the index.

## Convert TODO comments

```sh
lorebin todo --file src/envbuild.zig
lorebin todo --file src/envbuild.zig --line 42 --apply
```

Preview the matches before applying them. Without a file or line selector, `--apply` converts all recognized TODOs in the project. The scanner uses line-based rules for comment markers such as `// TODO:` and `# TODO:`. It can misread examples and multiline strings. It skips existing `TASK(...)` references, symbolic links, binary files and directories named `.git`, `.lorebin`, `tasks`, `.zig-cache`, `zig-out` or `node_modules`.

Lorebin creates each task before replacing the marker in the source file. If the source write fails, the task remains available. Check the created records before retrying.

## Use revisions and JSON

Every command accepts `--json`. Standard output contains a JSON object with `version` set to `1` and a command-specific `result`. Diagnostics go to standard error. Use a revision to reject a write when the file changed after you read it.

```sh
revision=$(lorebin show "$id" --json | jq -r .result.record.revision)
printf '%s\n' 'The wheel passed the JURECA check.' |
    lorebin append "$id" --section Verification --stdin --revision "$revision"
```

`close` also accepts `--revision`. For `todo --apply --file PATH`, use the source revision from the preview. Lorebin serializes its own edits and replaces files atomically. An external editor can still save during a Lorebin edit.

| Exit code | Meaning |
|---|---|
| `0` | Success |
| `1` | I/O, index or other runtime failure |
| `2` | Invalid arguments, malformed records or problems found by `doctor` |
| `3` | Missing project, path or record |
| `4` | Ambiguous ID or unresolved merge conflict |
| `5` | Stale revision |
