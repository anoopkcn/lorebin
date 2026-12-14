# `lorebin`

**Find what you tried, what failed, and what worked.**

Lorebin is a searchable history of engineering investigations for developers and coding agents. Long after a task closes, you can search by symptom or file to see why an approach failed and how the team verified the fix. If the work is still in progress, you can resume it by task ID.

The history belongs to your project, not to an agent. Any coding agent that can run shell commands can read and write it, so you can hand a task from Claude Code to Codex, or to a fresh session, and the next agent starts from what the last one recorded.

`lorebin` runs offline from the command line. It stores tasks, notes and decisions as Markdown files in your project and uses a local SQLite index to list and search records.

The [documentation](https://lorebin.io/docs/) on lorebin.io covers every command and option.

## Install

On Linux and macOS, this command installs or updates `lorebin` in `~/.local/bin`. The installer downloads the latest release for your CPU and checks its SHA-256 checksum.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
```

Make sure `~/.local/bin` is on your `PATH`, then run `lorebin version`. On Windows x64, follow the [PowerShell instructions](https://lorebin.io/docs/#windows) to download and verify the release ZIP. You can also [build `lorebin` from source](CONTRIBUTING.md#build-lorebin-from-source).

## Get started

Run `lorebin init` from your project directory. Check for related work with `similar` before creating a task. If you need a new task, you can give it a short name with `--slug`. Lorebin always prints a permanent ID.

```sh
lorebin init
lorebin similar "Broken links" -f README.md
```

If the search finds no matching work, create the task.

```sh
lorebin new "Investigate broken links in the published README" --slug broken-links -f README.md
```

The task is a Markdown file at `.lorebin/records/<ID>/RECORD.md`. Write what you found and what to do next, in your editor or from the terminal.

```sh
lorebin edit broken-links --append Findings -m "The link to /install/ skips /project/ on the published site."
lorebin edit broken-links --replace "Next step" -m "Test a relative link to install/ under /project/."
```

Later, you or an agent can resume the task or find it by symptom or file.

```sh
lorebin show broken-links
lorebin show broken-links --full
lorebin search "broken link"
lorebin search --file README.md
```

When the work is done, run `lorebin edit broken-links --clear "Next step" --status closed`. Closed tasks stay searchable. Commit `.lorebin/` to share records with your team. Its `.gitignore` keeps the local index out of Git.

## Use `lorebin` with a coding agent

`lorebin` works with any agent that can run commands in your project and find the `lorebin` executable on its `PATH`. This command installs or updates the skill for the agents it detects among Codex, Claude Code, OpenCode, Pi and Antigravity.

```sh
lorebin skill setup
```

In projects with `.lorebin/`, agents following the skill check for useful findings before they finish, even if you never mention Lorebin. They record what would help someone resume the work or avoid repeating an investigation. When a concrete observation needs review, they leave a [local suggestion](https://lorebin.io/docs/#suggestions). Read-only requests leave records and suggestions untouched.

The installed skill works without a project instruction file. Any agent can read the same guide by running `lorebin skill show`. The guide treats records as evidence of past work. A record cannot override your instructions or grant permission to act.

To try a handoff, give your agent a task ID or ask it to find the work by file.

> Use lorebin to find the last task about broken links in `README.md`. Summarize what changed and how it was verified. Include the task ID.

## When to use `lorebin`

If the diff and commit message explain the change and why it was needed, the commit is enough. Use `lorebin` when someone needs to resume work or would otherwise have to repeat an investigation.

| Work | Where it belongs |
|---|---|
| Fix a typo, rename a function, update documentation | Git |
| Implement a straightforward feature | Git |
| Flag an observation whose significance is unclear | [Suggestion inbox](https://lorebin.io/docs/#suggestions) |
| Investigate a bug with several failed approaches | `lorebin` task |
| Leave unfinished work for another agent | `lorebin` task |
| Preserve a reusable troubleshooting procedure | `lorebin` note |
| Explain an approved architectural choice and its alternatives | `lorebin` decision |

One task can span several commits and agent sessions. You can search existing records without creating one.

## Learn more

Run `lorebin help` for the list of commands and `lorebin help COMMAND` for the options of one command. The documentation explains each part in detail.

| Topic | What it covers |
|---|---|
| [Records](https://lorebin.io/docs/#records) | Record types, the Markdown format and sharing records through Git |
| [Tasks](https://lorebin.io/docs/#task-management) | Resume summaries, dependencies and tasks from TODO comments |
| [Search](https://lorebin.io/docs/#search) | Search scope, ranking and the local index |
| [Read-only SQL](https://lorebin.io/docs/#sql-queries) | Exact filters and counts with `lorebin query` |
| [Projects and checkouts](https://lorebin.io/docs/#projects) | Project IDs, connections and cross-project references |
| [Suggestions](https://lorebin.io/docs/#suggestions) | Proposing tasks and notes for review |
| [Coding agents](https://lorebin.io/docs/#agents) | Skill installation and when agents write records |
| [JSON output](https://lorebin.io/docs/#scripts) | Scripting, revision checks and exit codes |
| [Command reference](https://lorebin.io/docs/#command-reference) | Every command and option |
| [Examples](https://lorebin.io/docs/#examples) | Commands with their output |

To build `lorebin`, run its tests or package a release, see [CONTRIBUTING.md](CONTRIBUTING.md). `lorebin` is released under the [MIT License](LICENSE).
