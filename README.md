# `lorebin`

**Find what you tried, what failed, and what worked.**

Lorebin is a searchable history of engineering investigations for developers and coding agents. Long after a task closes, you can search by symptom or file to see why an approach failed and how the team verified the fix. If the work is still in progress, you can resume it by task ID.

`lorebin` runs offline from the command line. It stores tasks, notes and decisions as Markdown files in your project and uses a local SQLite index to list and search records.

## Install `lorebin`

`lorebin` runs on Linux, macOS and Windows x64. SQLite is included on all three platforms.

### Linux and macOS

Run this command to install or update `lorebin` in `~/.local/bin`. The installer downloads the latest release for your CPU, checks its SHA-256 checksum and runs `lorebin version` before replacing an existing copy.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
```

Make sure `~/.local/bin` is on your `PATH`. To choose another directory, set `LOREBIN_INSTALL_DIR` when you run the installer.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | LOREBIN_INSTALL_DIR="$HOME/bin" sh
```

You can also download the `x86_64` or `aarch64` archive for Linux or macOS from [GitHub Releases](https://github.com/anoopkcn/lorebin/releases) or [build `lorebin` from source](#build-lorebin-from-source). Run `lorebin version` to check your installation.

### Windows x64

Starting with version `0.3.1`, download `lorebin-x86_64-windows.zip` and `SHA256SUMS` from the same [GitHub release](https://github.com/anoopkcn/lorebin/releases). The ZIP contains `lorebin.exe` and `LICENSE`.

Open PowerShell in the download directory. These commands check the ZIP against the release checksum, extract it and print the installed version.

```powershell
$zip = "lorebin-x86_64-windows.zip"
$hash = (Get-FileHash $zip -Algorithm SHA256).Hash
if ((Get-Content .\SHA256SUMS) -notcontains "$hash  $zip") {
    throw "SHA-256 mismatch for $zip"
}
Expand-Archive $zip -DestinationPath .\lorebin
.\lorebin\lorebin.exe version
```

Copy `lorebin.exe` to a directory on your user `PATH` so you can run `lorebin` from any project. Windows accepts both `src\main.zig` and `src/main.zig` with `--file`. `lorebin` saves paths with forward slashes so the same records work on Linux and macOS.

To try an unreleased build, sign in to GitHub, open a successful run of the [CI workflow](https://github.com/anoopkcn/lorebin/actions/workflows/ci.yml) and download `lorebin-x86_64-windows` under **Artifacts**. Extract the ZIP and run `lorebin.exe version`. The release checksums apply only to the files on the corresponding release page.

## Create your first task

From your project directory, initialize `lorebin` and save the ID printed by `new` in a shell variable. In a POSIX shell or Git Bash, run these commands.

```sh
lorebin init
task=$(lorebin new "Investigate broken links in the published README" --file README.md)
lorebin ls
lorebin show "$task"
```

For Wndows in PowerShell, use the following commands.

```powershell
lorebin init
$task = lorebin new "Investigate broken links in the published README" --file README.md
lorebin ls
lorebin show $task
```

The output of `lorebin ls` looks like this. Your ID will differ.

```text
20261211-k7mx4p9q2v  [open task]       Investigate broken links in the published README
```

In a new shell, run `lorebin ls` to find the ID again. You can use a unique prefix of the part after the dash, such as `lorebin show k7mx` for the example above.

## Pick up where you left off

Open `.lorebin/records/<ID>/RECORD.md` in your editor, using the full ID. Keep the title and properties at the top. Below them, write what you found and what to do next.

```markdown
# Investigate broken links in the published README

- TYPE: task
- STATUS: OPEN
- FILES: README.md

## Findings

The installation link works in the local preview at `/`. The published site lives under `/project/`, so the link to `/install/` misses the project directory and returns 404.

## Next step

Serve the preview under `/project/` as in production and test a relative link to `install/`.
```

Save the file and run `lorebin resume "$task"` to check what the next person or agent will see. `resume` reads your edits directly. The next `ls`, `ready` or `search` picks them up automatically.

You can also write from the terminal. This command adds a verification result and creates the section if needed.

```sh
echo "Under /project/, the relative link opened /project/install/ and the original link returned 404." | lorebin append "$task" --section Verification --stdin
```

Remove completed instructions from `Next step` before running `lorebin close "$task"`. Closed tasks stay searchable.

## Find earlier work

Use `search` to find records by symptom, keyword or project-relative file path.

```sh
lorebin search "broken link"
lorebin search --file README.md
```

Search runs locally with SQLite FTS5 and uses the [Porter stemming algorithm](https://www.sqlite.org/fts5.html#porter_tokenizer) to match related English words. It shows the matching passages, explains why it selected the record and includes evidence from linked records. If you supply both a query and a file, records matching either can appear.

For exact filters or counts, use [`lorebin query`](#query) to run read-only SQL on this checkout's index. For example, count open tasks that list `README.md` in `FILES`.

```sh
lorebin sync
lorebin query "SELECT count(DISTINCT id) AS tasks
               FROM records JOIN files USING (doc)
               WHERE kind = 'task' AND status = 'OPEN' AND path = 'README.md'"
```

## Organize and share records

Use a note for reusable instructions and a decision to explain an approved choice. The `--source` option links a record to the work behind it.

```sh
lorebin new "How to check documentation links" --type note --source "$task"
lorebin new "Use relative links in project docs" --type decision
```

Commit `.lorebin/id`, `.lorebin/records/` and `.lorebin/.gitignore` to share your work. Put attachments beside `RECORD.md` and link to them with relative paths. Leave `.lorebin/cache/` out of Git.

## Use lorebin with a coding agent

The `lorebin` skill tells agents to use records as evidence of past work. Tasks, notes and decisions cannot override current instructions or grant permission to act. For example, an agent asked to summarize a task should report its proposed next step without carrying it out.

The agent needs access to the project and the `lorebin` executable on its `PATH`.

Preview the personal installation paths, install the skill for detected agents and check the result.

```sh
lorebin skill setup --dry-run
lorebin skill setup
lorebin skill status
```

The installed `SKILL.md` tells the agent to run `lorebin skill show`. That command prints the [guide](skills/lorebin/SKILL.md) bundled with the executable, so updating lorebin also updates the instructions. If `lorebin skill status` reports `outdated`, rerun `lorebin skill setup` to upgrade the installed file. See [`skill`](#skill) to select agents or install the skill in one project.

To try a handoff, give your agent a task ID or ask it to find the work by file.

> Use lorebin to find the last task about broken links in `README.md`. Summarize what changed and how it was verified. Include the task ID.

### When to use lorebin

If the diff and commit message explain the change and why it was needed, the commit is enough. Use `lorebin` when someone needs to resume work or would otherwise have to repeat an investigation.

| Work | Where it belongs |
|---|---|
| Fix a typo, rename a function, update documentation | Git |
| Implement a straightforward feature | Git |
| Flag an observation whose significance is unclear | [Local inbox](#submit-a-suggestion) |
| Investigate a bug with several failed approaches | `lorebin` task |
| Leave unfinished work for another agent | `lorebin` task |
| Preserve a reusable troubleshooting procedure | `lorebin` note |
| Explain an approved architectural choice and its alternatives | `lorebin` decision |

One task can span several commits and agent sessions. You can search existing records without creating one.


## Command reference

| What you want to do | Commands |
|---|---|
| Set up a project or check the CLI | [`init`](#init), [`project`](#project), [`help`](#help), [`version`](#version) |
| Manage the coding agent skill | [`skill`](#skill) |
| Create and update records | [`new`](#new), [`append`](#append), [`close`](#close), [`todo`](#todo) |
| Browse and resume work | [`ls`](#ls), [`ready`](#ready), [`show`](#show), [`resume`](#resume) |
| Find evidence and check links | [`search`](#search), [`sync`](#sync), [`query`](#query), [`ref`](#ref), [`doctor`](#doctor) |
| Submit and review suggestions | [`new --inbox` and `new --outbox`](#submit-a-suggestion), [`inbox` and `outbox`](#inbox-and-outbox), [`accept`](#accept), [`dismiss` and `withdraw`](#dismiss-and-withdraw) |

```text
lorebin [--root DIR] [--json] COMMAND [OPTIONS]
```

Square brackets mark optional arguments. A vertical bar separates alternatives. Replace uppercase names such as `DIR` and `ID` with your own values. Quote titles, headings and queries that contain spaces.

### Global options

| Option | Effect |
|---|---|
| `--root DIR` | Use this directory as the current checkout. By default, `lorebin` searches upward from the current directory for the nearest `.lorebin/`. |
| `--json` | Write a [versioned JSON result](#use-lorebin-in-scripts) to standard output. |
| `-h`, `--help` | Show the main menu or help for the selected command and exit. |
| `--` | Stop parsing options. Use this before a title or query that looks like a flag. |

The first command lists open tasks in another project as JSON. The second searches the current project for the query `--json`.

```sh
lorebin --root ../other-project ls --json
lorebin search -- --json
```

For a record ID, supply a full ID or a unique prefix of the part after the dash. `lorebin` checks all records, including closed tasks. Use full IDs in handwritten links and source comments such as `TASK(20261211-k7mx4p9q2v)`.

### `init`

`lorebin init` creates `.lorebin/records/` and `.lorebin/.gitignore` in the current directory. New projects also get a project ID in `.lorebin/id`. Use `lorebin --root DIR init` to initialize another existing directory. Running it again preserves the ID, records and ignore file.

### `project`

Run `lorebin project info` to see the current checkout's path and project ID, such as `p-20261212-k7mx4p9q2v`. Older projects work without an ID. To add one, run `lorebin project upgrade` once and commit `.lorebin/id` so other checkouts share it.

Keep the same ID across clones, linked worktrees and forks that contribute upstream. To manage a fork as an independent project, run `lorebin project fork` in its checkout. This assigns a new ID and saves the previous one in `.lorebin/forked-from`. Commit both files. Existing record IDs and links stay intact.

Lorebin registers checkouts with a project ID as you use them. The registry tracks the filesystem identity of `.lorebin/`, so using a checkout after a rename updates its path. If a move changes that identity, as a copy to another disk might, Lorebin registers a new location and lists the old one as unavailable.

| Command | Effect |
|---|---|
| `lorebin project list` | List registered paths and their availability. |
| `lorebin project discover DIR` | Register projects in or below `DIR`, skipping `.git`, build caches, symlinks and projects without IDs. |
| `lorebin project prefer DIR` | Choose the checkout for lookups from another project. |
| `lorebin project info ID` | Resolve a full project ID and print the selected checkout. |
| `lorebin project forget DIR` | Remove a path, its preference, outgoing connections, acceptance policy and default search scope from the registry. Files and suggestion history stay in place. Using the checkout again registers it again. |

Inside a checkout, commands use that checkout. An explicit `--root DIR` selects exactly that directory for `info`, `upgrade` and `fork`. From elsewhere, `project info ID` uses the preferred checkout or the only available one. If several are available without a preference, Lorebin lists the choices and exits with code `4`.

If a preferred checkout disappears or becomes an independent fork, lookups for the original project exit with code `3`. Use the moved checkout to register its new path, select a different checkout with `project prefer` or remove the old registration with `project forget`. Opening another clone never changes your preference.

The registry lives in `$XDG_DATA_HOME/lorebin/registry.sqlite`. By default, Lorebin uses `~/.local/share` on macOS and Linux and `%LOCALAPPDATA%` on Windows. Local record commands still work if the registry is unavailable.

#### Connections

To suggest a connection to other contributors, put one full project ID per line in `.lorebin/connections` and commit the file. Each user chooses which connections to enable. You can also enable a project that nobody has suggested.

Run these commands in the checkout that will read the other project's records, or select it with `--root DIR`.

| Command | Effect |
|---|---|
| `lorebin project connections` | Show suggested and locally enabled connections and their resolved paths. |
| `lorebin project connect ID` | Enable a connection from this checkout to the named project. |
| `lorebin project disconnect ID` | Disable that connection. The suggestion in Git stays in place. |
| `lorebin project scope` | Show this checkout's default search scope. |
| `lorebin project scope connected` | Restore the default of searching this checkout and all its enabled direct connections. |
| `lorebin project scope local` | Limit ordinary searches to this checkout and keep the connections available for `search --connected`. |
| `lorebin project acceptance [MODE]` | Show or set the acceptance policy for suggestions in this checkout. |

With the default `agent` policy, an agent can accept relevant suggestions within your instructions. Run `lorebin project acceptance manual` to require your explicit approval first. The agent guide governs this distinction because the CLI cannot tell who invoked it. Set `disabled` to block acceptance in the CLI. The policy follows the checkout when it moves. New clones and independent forks start in `agent` mode.

Connections work in one direction. Connecting A to B leaves B's permissions unchanged. The registry remembers the source checkout and its project ID, so a rename preserves connections while a new clone, worktree or independent fork starts with none. The target ID follows your checkout preference.

With the default scope, connecting A to B includes B in ordinary searches from A. The last query stays in A.

```sh
lorebin project connect p-20261212-k7mx4p9q2v
lorebin search "broken links"
lorebin search "broken links" --local
```

Only `search` uses this setting. Commands such as `ls`, `ready` and `resume` stay in the current checkout.

**Upgrading from earlier defaults.** Earlier versions defaulted to `local` search scope and `manual` acceptance, and stored no setting for `local` even when chosen explicitly. After upgrading, existing checkouts without an explicit setting switch to `connected` search and `agent` acceptance (explicitly saved acceptance policies are preserved). Run `lorebin project scope local` or `lorebin project acceptance manual` in any checkout where you want the previous behavior.

### Submit a suggestion

Use `lorebin new TITLE --inbox` when you notice something that might be useful but want someone else to judge whether it deserves a record. A title is enough. You can add files and tags, cite one local record with `--source ID` and explain what you observed with `--stdin`.

```sh
lorebin new "Check the install link under the published site path" --inbox --file README.md --stdin <<'EOF'
The link starts with a slash. It works in the preview at / but might skip the project directory on the published site. Try serving the preview under /project/.
EOF
```

Agents following the skill leave their own suggestions for the user or another agent to review. A reviewer can read the proposal with `lorebin inbox ID`, check the evidence and [accept](#accept) or [dismiss](#dismiss-and-withdraw) it.

Use `lorebin new TITLE --outbox PROJECT --source ID --stdin` to propose a task to another project on this machine. Cite one local record and supply a self-contained Markdown body that explains the finding, why it matters to the recipient and how to verify it. Lorebin sends the text and the source ID. The source record and attachments stay in the sending project.

```sh
recipient=p-20261212-k7mx4p9q2v
lorebin project connect "$recipient"
echo "Try a clean build after switching Python versions. Check which interpreter the cache reports." |
  lorebin new "Check the interpreter in cached builds" --outbox "$recipient" --source 20261030-r3nw8v2bk5 --stdin
```

Only `--outbox` requires a direct connection enabled in the sending checkout. Disconnecting blocks future submissions and leaves earlier ones available for review. Both forms default to a task and accept `--type note`. Decisions require maintainer approval and cannot be submitted through the inbox.

Both forms print a suggestion ID. An identical submission returns the existing ID if pending, or reports the current outcome. Lorebin compares the projects, source, type, title, exact body and any files and tags. You can resend a withdrawn suggestion. Add `--resubmit` to send a dismissed suggestion again.

**Upgrading scripts.** Replace `suggest TITLE --to PROJECT` with `new TITLE --outbox PROJECT` and keep `--source ID --stdin`. The first use of the registry upgrades it to schema 4 and preserves the review history. Older binaries that expect schema 3 cannot use the upgraded registry.

### `inbox` and `outbox`

Run `lorebin inbox` to list actionable suggestions. A `From:` line identifies the sending project. Suggestions without one are local. Run `lorebin outbox` to see submissions to other projects and their outcomes. The `To:` line identifies the recipient.

```text
20261213-1hme1kbhf7  [pending note]    Test links under a subdirectory
                     From:             p-20261211-8m3m59asqw
```

All checkouts of a project on this machine share the history in the local registry. It survives index rebuilds and stays outside Git. Pending items stay out of `ls`, `ready` and `search`. The optional [`new --similar` lookup](#new) includes actionable inbox items.

Use `inbox ID` or `outbox ID` with a full suggestion ID to read the body and source. For lists, use `--all` for the full history or `--status STATE` to filter by `pending`, `accepting`, `accepted`, `dismissed` or `withdrawn`.

### `accept`

In the receiving checkout, review the proposal with `lorebin inbox ID` and check `lorebin project acceptance`. Run `lorebin accept ID` to create the proposed task or note. The command prints the local record ID. With `--json`, `result.id` identifies the suggestion and `result.record_id` identifies the record.

The new record contains the submitted text and the suggestion ID in `SUGGESTION`. A local proposal keeps its files, tags and optional `SOURCE`. If it cites a record, start acceptance in a checkout that contains that record. A proposal from another project gets the qualified source ID in `ORIGIN` and can be accepted while the sender is offline. Review and commit the record as you would any other local change. Acceptance does not approve a change to an existing project decision.

If acceptance stops partway through, the inbox shows `accepting`. Retry `lorebin accept ID` in the same checkout. Lorebin reserves the record ID before writing, so a retry uses that ID even after a move. If the file is missing, the current acceptance policy applies. If the matching record already exists, Lorebin finishes the registry update without rewriting the file or requiring another approval.

Lorebin reports a conflict if another record occupies the reserved ID. Once acceptance is complete, repeating the command returns the same record ID. If someone later deletes the record, Lorebin reports it missing and leaves it deleted.

### `dismiss` and `withdraw`

Use `lorebin dismiss ID` to decline a pending inbox item. An optional `--reason "Already fixed"` explains the decision in the history and in the sender's outbox for cross-project proposals. Use `lorebin withdraw ID` to retract a pending suggestion sent to another project. To correct a proposal, dismiss the local item or withdraw the outgoing one and submit a replacement.

### `help`

`lorebin help`, `lorebin -h`, `lorebin --help` and `lorebin` with no arguments show the same menu, with commands grouped by purpose.

Use `lorebin help ls` or `lorebin ls --help` to see how to use `ls` and what each option does. For a subcommand, use `lorebin help skill setup` or `lorebin skill setup -h`. Help works outside a project and exits without running the command.

### `version`

`lorebin version` and `lorebin --version` print the installed CLI version. Neither requires a project.

### `skill`

Run `lorebin skill` to list the subcommands or `lorebin skill show` to read the guide without installing anything. The installed `SKILL.md` contains a YAML header that agents use to discover the skill. Both `skill show` and the `result` string from `skill show --json` return the Markdown guide without that header. Every `skill` command works before `lorebin init`.

```sh
lorebin skill setup --agent codex --agent claude
lorebin skill setup --project --agent opencode
lorebin skill status --project --json
lorebin skill remove --project --agent opencode --dry-run
```

`setup` checks for agent executables on `PATH` and local agent configuration. If it finds no agents, it uses `~/.agents/skills` for personal installs or `.agents/skills` for project installs. `status` and `remove` check all supported locations in the selected scope. Repeat `--agent NAME` to select specific agents for any of these three commands.

`lorebin` writes `lorebin/SKILL.md` under each selected directory. Each output line lists the agents that share that file. For example, removing the project skill for OpenCode also removes it for Codex, Pi and Antigravity.

| Agent | Personal directory | Project directory |
|---|---|---|
| [Codex](https://developers.openai.com/codex/skills/) (`codex`) | `~/.agents/skills` | `.agents/skills` |
| [Claude Code](https://code.claude.com/docs/en/skills) (`claude`) | `~/.claude/skills` | `.claude/skills` |
| [Pi](https://github.com/badlogic/pi-mono/blob/main/packages/coding-agent/docs/skills.md) (`pi`) | `~/.agents/skills` | `.agents/skills` |
| [Antigravity](https://antigravity.google/docs/skills/) (`antigravity`) | `~/.gemini/config/skills` | `.agents/skills` |
| [OpenCode](https://opencode.ai/docs/skills/) (`opencode`) | `~/.agents/skills` | `.agents/skills` |

For personal installs, `~` refers to `HOME`. On Windows, `lorebin` uses `USERPROFILE` if `HOME` is empty or unset. `CLAUDE_CONFIG_DIR` overrides `~/.claude`. With `--project`, `lorebin` uses the nearest directory containing `.lorebin` or `.git`, falling back to the current directory. Use `--root DIR` with `--project` to select an exact directory.

Use `--dry-run` with `setup` or `remove` to preview changes. Lorebin compares the entire file with known installations so that edits are protected even when the `lorebin-stub` version in the header is unchanged.

| State from `skill status` | `skill setup` | `skill remove` |
|---|---|---|
| `current` | Leave the file unchanged | Remove the file |
| `outdated` | Upgrade an unchanged older installation | Remove the file |
| `missing` | Install the file | Do nothing |
| `unmanaged` | Stop unless you pass `--force` | Stop |
| `unsafe` | Stop, even with `--force` | Stop |

Review an edited or unrecognized file before using `setup --force` to replace it. Lorebin refuses to replace symlinks. In JSON, each entry in `result.steps` reports the initial `state` and the proposed `change`. Scripts that checked for `managed` should handle both `current` and `outdated`. For an outdated file, `setup` reports `upgrade`. If `result.conflict` is true, Lorebin applies no changes.

### `new`

`lorebin new TITLE [OPTIONS]` creates a record and prints its full ID. Tasks start open. To [submit a suggestion](#submit-a-suggestion) for review, choose one of `--inbox` or `--outbox PROJECT`. You get a suggestion ID and the record is created only on acceptance.

| Option | Effect |
|---|---|
| `--type TYPE` | Create a `task` (the default), `note` or `decision`. |
| `--stdin` | Read a nonempty Markdown body from standard input. |
| `--inbox` | Propose a local task or note. |
| `--outbox PROJECT` | Send a task or note to a connected project. Requires `--source ID` and `--stdin`. |
| `--resubmit` | Submit a dismissed suggestion again with `--inbox` or `--outbox`. |
| `--tag TAG` | Add a label such as `bug`. |
| `--file PATH` | Associate a project-relative path with the record for `search --file`. |
| `--similar` | After saving a task, show up to three similar open tasks and three similar inbox items. |
| `--depends-on ID` | Keep this task out of `ready` until the referenced local task closes. |
| `--source ID` | Cite a supporting record in this project or use `PROJECT/ID` to cite one in another project. |
| `--origin PROJECT/ID` | Record the source of a contribution in `ORIGIN`, even when the source project is offline. |
| `--supersedes ID` | Replace a local note with a note or a local decision with an approved decision. This affects the order of `search` results. |

You can repeat `--file` and `--tag` for direct records and local suggestions. Both suggestion forms accept a single local source. Only direct records support `--similar`, `--origin`, `--depends-on` and `--supersedes`. For direct records you can qualify sources and repeat `--source`, `--depends-on` and `--supersedes`.

```sh
review=$(lorebin new "Review the docs" --similar --tag docs --file README.md --file docs/install.md)
lorebin new "Publish the docs" --depends-on "$review"
```

With `--similar`, Lorebin checks the local index for open tasks, including blocked ones. It also checks local and incoming tasks and notes in this project's inbox. These include pending proposals and interrupted acceptances. Each list ranks shared paths first, followed by title matches. The command prints matches and reasons on standard error so `review` still holds just the new ID. Read a matching task with `lorebin show ID` and a proposal with `lorebin inbox ID`. The lookup leaves the inbox unchanged.

With `--similar --json`, read the new ID from `.result.id`, task matches from `.result.similar` and inbox matches from `.result.similar_inbox`. Each match includes `id`, `title` and `reasons`. An empty list means no matches. If a lookup fails, Lorebin keeps the saved task, warns on standard error and returns `null` for the affected list.

To cite another project, join its full project ID and full record ID with `/`. You can find project IDs with `lorebin project list`.

```sh
source_id=p-20261212-k7mx4p9q2v/20261030-r3nw8v2bk5
lorebin new "Check the build cache" --source "$source_id"
lorebin new "How to reproduce a stale cache" --type note --origin "$source_id"
```

`--source` checks that the record exists in the [selected checkout](#project). `--origin` checks the ID format only, so you can preserve the original citation if the sender's checkout is unavailable. Neither option changes your search scope or enables a connection.

### `append`

`lorebin append ID --section HEADING --stdin [--revision HASH]` adds text to a record and prints its ID. Both `--section` and `--stdin` are required.

| Option | Effect |
|---|---|
| `--section HEADING` | Append to the last matching heading, ignoring case. Omit the Markdown `#` marks. `lorebin` creates a level-two heading if none matches. |
| `--stdin` | Read the text from standard input, for example from a pipe or a redirected file. |
| `--revision HASH` | Reject the edit if the record has changed since you read it. |

```sh
echo "Check the installation guide." | lorebin append "$review" --section "Next step" --stdin
```

### `close`

`lorebin close ID [--revision HASH]` changes only the task status to `CLOSED` and prints the ID. Use `--revision HASH` to [check for intervening edits](#use-lorebin-in-scripts). Only tasks can be closed.

### `ls`

`lorebin ls [-a | -c] [--type TYPE] [-r] [--cached]` lists records in ID order. By default it lists open tasks, including blocked ones.

The `ls`, `ready`, `search`, `inbox` and `outbox` commands show the ID, a label such as `[open task]` or `[pending note]`, and the title. In a terminal, long titles and details wrap to fit the window. Lorebin skips wrapping when you pipe or redirect the output. Use `--json` in scripts that need individual fields.

| Option | Effect |
|---|---|
| `-a`, `--all` | All tasks, notes and decisions. |
| `-c`, `--closed` | Closed tasks only. |
| `--type task` | Open tasks by default. Add `-a` for both open and closed tasks or `-c` for closed tasks. |
| `--type note` | Notes only. |
| `--type decision` | Decisions only, including superseded decisions. |
| `-r`, `--reverse` | Reverse ID order so the most recent records appear first. |
| `--cached` | List records from the [local index](#sync) without checking Markdown for changes. |

You cannot combine `-c` with `-a`, `--type note` or `--type decision`.

```sh
lorebin ls -a --type task
lorebin ls -a -r
lorebin ls --type note
```

### `ready`

`lorebin ready [--cached]` lists open tasks you can start. A task stays blocked if any dependency is missing, is still open or refers to a record other than a task. With `--cached`, Lorebin checks dependencies against the [local index](#sync) and skips the Markdown files.

### `show`

`lorebin show ID` prints the full ID, current revision hash and complete Markdown record. Use `--json` to read the revision from `.result.record.revision` and the Markdown from `.result.text`.

### `resume`

`lorebin resume ID` summarizes the objective, latest progress, verification, unresolved dependencies and next step. It uses the title when the `Objective` section is missing. The last nonempty `Attempts`, `Findings`, `Progress` or `Resolution` section supplies the progress summary. Use `Verification` and `Next step` for the other handoff details. The optional `VERIFIED` property supplies the date of the check.

With `FILES` and a `VERIFIED` date in `YYYY-MM-DD` format, `resume` reports the number and latest date of local Git commits affecting each listed path after that UTC day. It skips same-day commits because the time of the check is unknown. A successful Git lookup excludes uncommitted edits.

Outside a Git repository or if the history lookup fails, `resume` labels later modification dates as approximate. Copying or touching a file can change its timestamp without changing its contents. Use a warning as a reason to repeat the check. Missing files and symlinks are skipped when checking timestamps.

When there are warnings, `resume --json` includes `.result.changed_files`. Each entry gives the `path`, `source` (`git` or `mtime`), `latest` UTC date, `commits` count and `approximate` flag. For modification times, `commits` is `null` and `approximate` is `true`.

### `search`

`lorebin search` returns ranked passages, their source paths and the reasons for each match. Supply a query, a file or both. The results include tasks, notes and decisions, including closed tasks.

By default, `search` checks Markdown for changes in each selected checkout. To repeat a query against the [existing index](#sync), use `lorebin search --cached "broken links"`.

If you used `lorebin context`, replace the command name with `lorebin search`. Scripts that used the old line-based `search --json` output should read `.result.matches[].passages` for ranked passages and `.result.omitted` for the number that did not fit.

Each JSON passage has a `heading`, `text` and `line`. To jump to the start of the passage, open the match's `record.path` at `line`, counting from 1. A title-only passage points to the title. The line number refers to `record.revision`. If the file has changed since that revision, rerun the search without `--cached` to refresh the location.

| Option | Effect |
|---|---|
| `--local` | Search only the current checkout. |
| `--connected` | Search the current checkout and its [enabled connections](#connections). |
| `--depth N` | With `--connected`, follow up to `N` connections in sequence. The default is one. Use a positive integer. |
| `--project ID` | Search only the named project. Repeat this option to select several full project IDs from `lorebin project list`. |
| `--global` | Search the current checkout and all registered projects. |
| `--cached` | Search the existing index in each selected checkout without checking Markdown or rebuilding the index. |
| `--file PATH` | Match the exact project-relative path in a record's `FILES` property. When you also supply a query, records matching only the query can still appear. |
| `--max-bytes N` | Share `N` bytes across all selected projects' headings and passages. The default is 8000. Metadata and formatting are outside this limit. |

By default, Lorebin searches the current checkout and all its enabled direct connections. Run `lorebin project scope local` to limit searches to the current checkout. Choose one explicit scope to override the checkout setting for a single query. Both `--project` and `--global` work outside a checkout and can search registered projects without a connection.

Lorebin searches each project once, using the current checkout for its own project and the [checkout preference](#project) for other projects. If a project is unavailable or ambiguous, Lorebin reports it on standard error and returns results from the remaining projects.

If A connects to B and B connects to C, running `lorebin search quartz --connected` in A searches A and B. Add `--depth 2` to include C through the selected checkout of B. If Lorebin cannot resolve B, it skips that route to C. A cycle never causes a second search of the same project.

Connected, named and global searches show the project ID and checkout root for each match, even when no connections are enabled. JSON includes these as `project.id` and `project.root`, alongside `project.local` and the project-relative `record.path`. A legacy checkout has a null project ID in global searches. Local searches—including default searches in a legacy checkout or when the registry is unavailable—omit the project details, so scripts that read `project` should pass an explicit scope.

`search` matches related English word forms, so `reinstall` can find `reinstalls`. It also looks for an identifier's parts together in a record. For example, `load_record` can find `loadRecord` or `load-record`. When a query includes more distinctive words, `lorebin` skips common English words such as `the` and `is`.

Full record IDs, references and explicit file matches rank ahead of text matches. Among text matches, an exact word ranks ahead of a match based only on stemming. A word in a title or tag carries more weight than the same word in the body. Among body sections, `lorebin` favors `Symptoms`, `Cause`, `Attempts`, `Findings` and `Resolution`. Each result explains what matched.

When scores tie, local matches come first. Shared files, tags and record links affect ranking within each project. Lorebin follows `SUPERSEDES` chains to favor the current note or decision. A replacement must have the same type as its target and pass the [status check](#doctor). A missing status is allowed.

For example, if only the current decision matches a query, a `PROPOSED` replacement can still appear after the direct matches as related evidence. If the proposal matches the query itself, Lorebin ranks it on that match.

Within a record, matching passages get the byte budget first. Lorebin prints whole passages in reading order and reports how many it omitted.

```sh
lorebin search --file README.md
lorebin search "broken links" --file README.md --max-bytes 2000
lorebin search "broken links" --global --max-bytes 2000
lorebin search "broken links" --project p-20261212-k7mx4p9q2v --project p-20261212-3wetb0ccfs
```

The index can match word forms but cannot infer arbitrary synonyms. When writing a task, include the symptom in words someone might search for before they know the cause.

### `sync`

`lorebin sync` updates this checkout's SQLite index from Markdown and reports how many records were added, updated and removed. It leaves the files untouched. With `--json` the counts are in `.result.added`, `.result.updated` and `.result.removed`. A change to a file's timestamp alone does not count as an update.

By default, `ls`, `ready` and `search` do the same check for changes from an editor or Git. The first run of any of these commands or `sync` builds the full index in `.lorebin/cache/index.sqlite`. [`query`](#query) always reads the last saved index and skips the file check.

Once the index exists, `new`, `append` and `close` update just the record they save. The optional lookup in `new --similar` runs a local search after the save. `show` and `resume` always read Markdown directly.

To check the files once before a batch of queries, run the following commands.

```sh
lorebin sync
lorebin ready --cached
lorebin ls --cached --type decision
lorebin search --cached --local "broken links"
```

`--cached` reads the last committed index without checking the files. It can miss external edits and still show deleted records. If the index is missing or unusable, run `lorebin sync` or repeat the query without `--cached`.

If a record is invalid, the refresh fails and the previous valid index stays available. If a save succeeds but the index update fails, Lorebin prints the record ID and warns on standard error. The Markdown is safe. Run `lorebin sync` after fixing the problem.

### `query`

`lorebin query (SQL | --stdin) [--json]` runs one read-only SQLite statement against the current checkout's [existing index](#sync). Pass SQL as a quoted argument or use `--stdin` to read it from standard input.

Run `lorebin sync` to build the index or pick up changes from an editor or Git. Use `--root DIR` on both commands to choose another checkout. `query` never refreshes the index, opens the project registry or follows connections.

Inspect the schema before writing a query. The tables can change between Lorebin versions.

```sh
lorebin query "SELECT name, sql FROM sqlite_schema WHERE type = 'table'"
lorebin query "PRAGMA table_info(records)"
lorebin query "SELECT kind, count(*) FROM records GROUP BY kind" --json
```

Use `records.id` with `lorebin show` or `resume`. The integer `doc` joins rows within the current index and can change when Lorebin rebuilds it.

| What you need | Where to find it |
|---|---|
| Record summaries | Select `id`, `title`, `kind`, `status` and `verified` from `records`. |
| File paths and tags | Join `files` or `tags` on `doc` and select `files.path` or `tags.tag`. |
| Dependencies and citations | Join `links` on `doc` and filter `links.kind` by `'DEPENDS-ON'` or `'SOURCE'`. The referenced ID is in `links.target`. |
| Headings and full Markdown | Join `sections` or `content` on `doc` and select `sections.heading` or `content.markdown`. |
| Full-text matches | Join `docs.rowid` to `records.doc` and filter with `docs MATCH 'broken links'`. |

This query finds the ten files associated with the most open tasks. `DISTINCT` counts each task once per path, even if the record lists a file twice.

```sh
lorebin query --stdin <<'SQL'
SELECT path, count(DISTINCT id) AS tasks
FROM records JOIN files USING (doc)
WHERE kind = 'task' AND status = 'OPEN'
GROUP BY path
ORDER BY tasks DESC, path
LIMIT 10;
SQL
```

Text output starts with column names and separates fields with tabs. Lorebin escapes tabs and line breaks inside values. With `--json`, `.result.columns` lists the column names and `.result.rows` contains an array of values for each row in the same order. If nothing matches, the column names remain and `.result.rows` is empty. Finite numbers and nulls keep their JSON types. Lorebin prints blobs as hexadecimal strings such as `X'00FF'`. See the [sample query and JSON result](#try-the-sample-investigation).

Lorebin holds the result in memory until the statement succeeds. Use `LIMIT` to keep large reports manageable.

Lorebin rejects writes, database attachments, changes to SQLite settings and multiple statements. A missing or incompatible index returns exit code `1`. Invalid or disallowed SQL returns exit code `2` with a diagnostic on standard error.

### `ref`

`lorebin ref ID` finds lines in records and source files that mention the full ID. Each result gives the path, line number and matching text. Source files follow the [same exclusions as TODO scans](#todo).

Use `lorebin ref p-20261212-k7mx4p9q2v/20261030-r3nw8v2bk5` to find citations of another project's record. Lorebin checks that the target exists in the selected checkout, then scans the current checkout for the full qualified reference. A local lookup such as `lorebin ref r3nw8` skips qualified references, even when both projects have the same record ID.

### `doctor`

`lorebin doctor` reports missing link targets, dependencies on non-task records and cycles in `DEPENDS-ON` or `SUPERSEDES` links. It also flags a closed task if its `Next step` section still contains text. Clear completed instructions so `resume` stops showing them. Track unfinished work in a separate task linked with `--source ID`.

Use `SOURCE` to cite a record while proposing a change. The `doctor` command flags `SUPERSEDES` on tasks, between different record types and on replacements marked as unapproved. Search treats these links as citations and gives the replacement no extra priority.

The status check recognizes `DRAFT`, `PROPOSED`, `PENDING`, `IN REVIEW`, `PENDING APPROVAL`, `UNAPPROVED`, `NOT APPROVED`, `DEFERRED`, `REJECTED` and `WITHDRAWN`, ignoring case. Notes and decisions can omit `STATUS`. Other labels have no effect on this check.

The command prints nothing in text mode when the checks pass. If it finds problems, it reports each record path, line number and reason and exits with code `2`. In `--json` output, `target` holds the link target or `null` for a section heading.

For qualified `SOURCE` and `ORIGIN` links, `project unavailable` means Lorebin could not open the project. If the checkout moved, run `lorebin project info` in its new location. For `ambiguous project`, use `lorebin project prefer DIR` to choose a checkout. A `missing target` means the selected checkout lacks the cited record. These problems leave local search and task readiness unchanged.

### `todo`

`lorebin todo [--file PATH [--line N] [--revision HASH]] [--apply]` previews source comments that can become tasks. The scanner can mistake examples or multiline strings for comments.

| Option | Effect |
|---|---|
| `--file PATH` | Limit the scan to one project-relative source file. |
| `--line N` | Select one line, starting at line 1. This requires `--file`. |
| `--revision HASH` | When applying changes, reject the write if the source file has changed since the preview. This requires `--file`. |
| `--apply` | Create tasks and replace the selected `TODO` markers with `TASK(<ID>)`. |

Check the preview before applying changes.

```sh
lorebin todo --file src/main.zig
```

To convert one comment, use its line number from the preview.

```sh
lorebin todo --file src/main.zig --line 42 --apply
```

**`lorebin todo --apply` without a file or line converts every recognized TODO in the project.** `lorebin` creates each task before replacing `TODO` with `TASK(<ID>)`. If a source edit fails, check `lorebin ls` before retrying.

In a Git repository, `todo` and `ref` skip files that Git ignores. You can scan an ignored file with `todo --file`.

With or without Git, `lorebin` skips directories named `.git`, `.lorebin`, `tasks`, `.zig-cache`, `zig-out`, `zig-pkg` and `node_modules`. This also applies to files named with `--file`.

## Use `lorebin` in scripts

Add `--json` to any command. Standard output contains a JSON object with a schema `version` and a command-specific `result`. Diagnostics go to standard error.

To avoid overwriting someone else's edits, pass the revision you read to `append` or `close`. This example uses `jq` to extract the revision. Set `task` to the ID of the open task you want to close.

```sh
revision=$(lorebin show "$task" --json | jq -r .result.record.revision)
lorebin close "$task" --revision "$revision"
```

If the file changed, `lorebin` rejects the write. Read the record again before retrying. For `todo --apply --file PATH`, use the source revision from the matching entry in the JSON preview, such as `.result[0].revision` for the first match.

| Exit code | Meaning |
|---|---|
| `0` | Success |
| `1` | I/O, index or other runtime failure |
| `2` | Invalid arguments, invalid or disallowed SQL, malformed records or problems found by `doctor` |
| `3` | Missing project, path, record or suggestion in the requested view |
| `4` | Ambiguous ID, unresolved merge conflict, conflicting suggestion state or skill installation conflict |
| `5` | Stale revision |

## Build `lorebin` from source

Use Zig 0.17.1 to build `lorebin`. Zig downloads the SQLite source pinned in `build.zig.zon` on the first build and compiles it into `lorebin` with FTS5 full-text search enabled. You can build and run `lorebin` without installing SQLite.

On Linux and macOS, run these commands from the `lorebin` repository to build the executable and make it available in your current shell.

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin version
```

On Windows x64, run these commands in PowerShell with Git and Zig on your `PATH`.

```powershell
git clone https://github.com/anoopkcn/lorebin.git
Set-Location lorebin
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
$env:Path = "$PWD\zig-out\bin;$env:Path"
lorebin version
```

For future sessions, copy `lorebin` or `lorebin.exe` from `zig-out/bin/` to a directory on your `PATH`. To prepare for an offline build, run `zig build --fetch` while connected and keep the downloaded sources in `zig-pkg/`.

## Run the tests

On Linux and macOS, run the full suite from the `lorebin` repository. It uses a POSIX shell, `realpath` and `jq`.

```sh
zig build test
```

To compare search ranking across builds, run `zig build ranking`. It copies 32 closed tasks from [the fixed test project](tests/ranking/.lorebin/records) into a temporary directory. Each [query](tests/ranking/queries.tsv) names its source, expected record, file and search text. A dash marks an unused field. The benchmark uses local search with an 8,000-byte passage budget and does not need Git.

The report shows where each expected record ranked, how often it appeared in the first three results and the mean reciprocal rank. A first-place result contributes 1, a second-place result contributes 0.5 and a missing result contributes 0. The report counts queries that should return nothing separately.

On Windows x64, run the CI smoke test from Git Bash. It checks record updates, search, concurrent writes, file paths and project skill installation in a temporary directory.

```sh
zig build -Dtarget=x86_64-windows-gnu -Doptimize=ReleaseSafe
bash tests/smoke.sh zig-out/bin/lorebin.exe
```

## Try the sample investigation

From the `lorebin` repository, compare these commands against the records in `tests/zenv`. You can run them without initializing a project.

```sh
lorebin --root tests/zenv search "reinstall" --max-bytes 300
lorebin --root tests/zenv resume r3nw
```

The first `search` result matches `reinstall` to `reinstalls` in a closed task's title. Its findings explain why pinning the version failed. The resolution describes the workaround. Use `resume` with the short ID `r3nw` to read the handoff summary.

To find every record that lists `src/envbuild.zig`, query the sample checkout's index. The task is closed. The note has no status, so its third value is `null`.

```sh
lorebin --root tests/zenv sync
lorebin --root tests/zenv query --json --stdin <<'SQL'
SELECT id, kind, status
FROM records JOIN files USING (doc)
WHERE path = 'src/envbuild.zig'
ORDER BY id;
SQL
```

```json
{
  "version": 1,
  "result": {
    "columns": ["id", "kind", "status"],
    "rows": [
      ["20261030-r3nw8v2bk5", "task", "CLOSED"],
      ["20261211-k7mx4p9q2v", "note", null]
    ]
  }
}
```

## Package a release

Run `zig build release` with `tar` and `zip` on your `PATH`. It creates five archives in `zig-out/releases/`. Linux and macOS each get `x86_64` and `aarch64` tarballs. Windows x64 gets `lorebin-x86_64-windows.zip`. Each archive contains the executable and the license. The Linux binaries link statically against musl.

To publish a release, set `.version` in `build.zig.zon`, commit the change and push a matching tag such as `v0.3.0`. The [release workflow](.github/workflows/release.yml) checks the version, runs the tests and verifies the installer on Linux. It extracts the Windows ZIP on a Windows runner, checks the version and runs the smoke test. Once the checks pass, it publishes all five archives and `SHA256SUMS` on GitHub Releases.
