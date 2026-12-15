# `lorebin`

**Find what you tried, what failed, and what worked.**

Lorebin helps developers and coding agents pick up unfinished work and find past fixes, from any project which has lorebin records. Search by symptom or file to see what failed and how the team verified the fix. Pickup from where you left off or hand off work to another agent without repeating the investigation.

Lorebin runs offline. It stores tasks, notes and decisions as Markdown files in your project and builds a local SQLite index for search. Commit the records to Git so teammates and agents can read them without access to the original conversation.

The [command reference](https://lorebin.io/docs/#command-reference) covers all commands and options.

## Install

On Linux and macOS, this command installs or updates `lorebin` in `~/.local/bin`. The installer downloads the latest release for your CPU and checks its SHA-256 checksum.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
```

Make sure `~/.local/bin` is on your `PATH`. On Windows x64, follow the [PowerShell instructions](https://lorebin.io/docs/#windows) to download and verify the release ZIP.

Run `lorebin help` to check your installation and see the available commands.

## Get started

Suppose a link in `README.md` works locally but breaks on the published site. In your project directory, initialize Lorebin and check for related work. The examples use a POSIX shell or Git Bash.

```sh
lorebin init
lorebin similar "Broken links" --file README.md
```

`similar` checks your project's registered worktrees, its shared inbox and its enabled direct connections. It explains which title words or file paths matched, including for closed tasks. Use `--local` to check just this checkout and the shared inbox.

If a matching task has the slug (short name) `broken-links`, read it with `lorebin show broken-links --full`. For another checkout, use the path from the result with `lorebin --root DIR show broken-links --full`. If you don't know the slug, use the ID from `similar`.

Use `lorebin new --check TITLE` to check for duplicates in this checkout and its shared inbox when creating a record or local suggestion. If Lorebin finds a likely duplicate, it saves nothing, lists up to three candidates and exits with code `4`. Check the matches, then update the existing record or omit `--check` for distinct work. Use `similar` for a wider check across worktrees and projects.

If you need a new task, give it a title, a slug and the path to the affected file.

```sh
lorebin new "Investigate broken links in the published README" \
  --slug broken-links --file README.md
```

`new` prints the permanent task ID. The optional `--slug` lets you use `broken-links` in later commands. Run `lorebin edit broken-links` to open the Markdown file in your editor, or update individual sections from the terminal.

```sh
lorebin edit broken-links --append Findings \
  -m "The link to /install/ skips /project/ on the published site."
lorebin edit broken-links --replace "Next step" \
  -m "Test a relative link to install/ under /project/."
```

Use `show` to read the latest finding and the next step. Run `lorebin list` or `lorebin ls` to see open tasks, newest first. In a terminal, the default list also counts open tasks, current notes and decisions, and inbox items. Piped output and JSON omit the counts.

Run `lorebin list --current` to include current notes and decisions alongside open tasks. Use `lorebin list --type note` or `lorebin list --type decision` to browse one type. Add `-r` or `--reverse` to start with the oldest records.

To see what changed during a recent session, run `lorebin list --all --updated -n 10`. This includes older tasks that someone edited or closed.

Search covers tasks, notes and decisions, including closed tasks. The last command finds records that list `README.md` in their `FILES` property.

```sh
lorebin show broken-links
lorebin list
lorebin search "broken link"
lorebin search --file README.md
```

For a quick lookup, `lorebin search --brief "broken link"` lists up to five IDs and titles. Use `-n` to change the limit. Open a promising result with `lorebin show ID --brief` or read the complete task summary with `lorebin show ID`. Copy the whole `PROJECT/ID` for a match from another project.

Once you have tested the fix, record the result, remove the completed next step and close the task in one edit.

```sh
lorebin edit broken-links --append Resolution \
  -m "The relative link opened under /project/ and at the site root." \
  --clear "Next step" --status closed
```

Closed tasks stay searchable. You can rename the slug with `lorebin edit broken-links --slug readme-links` or remove it with `lorebin edit broken-links --remove-slug`. Links between records use permanent IDs, so they keep working either way.

The task file is at `.lorebin/records/<ID>/RECORD.md`. Commit `.lorebin/` to share the project ID and records. Its `.gitignore` keeps the local index out of Git.

## Keep guidance current

Edit a note when its instructions change. When an approved decision replaces an earlier one, use `lorebin new "Use UTC for reports" --type decision --supersedes ID`. A note can also replace another note. Search follows the chain to the current guidance even when only the old wording matches. Use `lorebin list --all` to find earlier records and `lorebin show ID` to see what replaced one.

To delete an unwanted record, preview `lorebin remove ID --dry-run --json`. Check the title, references and attachments. Use the returned full ID and revision with `lorebin remove ID --revision HASH`. Removal is permanent and stops if the record directory contains other files or Lorebin finds references in this checkout. Check other projects and checkouts separately.

## Keep the index up to date

Lorebin builds a SQLite index the first time you list records, search, check for similar work or replacements, or look up a short ID or slug. These lookups then read the index without checking for external changes. Lorebin updates the index whenever it saves or removes a record.

If you edit, add or delete a `RECORD.md` directly, run `lorebin sync ID` with the full ID from its directory name. You can pass several IDs at once.

```sh
lorebin sync k7mx4p9q2v8d r3nw8v2bk5ft
```

After a merge, pull or branch switch that changes records, or whenever you are unsure which records changed, run `lorebin sync` without IDs. It checks all records in this checkout and leaves Markdown untouched. To update another checkout, run `lorebin --root DIR sync`.

## Record IDs and creation time

A record ID such as `k7mx4p9q2v8d` contains 12 random characters. In a terminal, lists and local searches show the first four and add characters until the prefix is unique. You can run `lorebin show k7mx` or use a slug. Suggestion IDs start with `s-` and project IDs start with `p-`.

Use the full ID in lasting references. A prefix can become ambiguous as records accumulate. `lorebin new`, piped output and JSON give you the full ID.

Every task, note and decision requires a `CREATED` timestamp. `lorebin new` adds it automatically. If you [write a record by hand](https://lorebin.io/docs/#record-format), include exactly one line such as `- CREATED: 2026-12-13T04:12:08.321Z` alongside `TYPE`. Use UTC with three digits for milliseconds. Keep the original timestamp when editing the record.

`lorebin list` sorts records by creation time. Add `--updated` to sort by the last recorded change instead. Both orders put the newest time first and break ties by full ID. When two search results from the same project rank equally, the older record still appears first.

Lorebin sets `UPDATED` to the creation time and refreshes it when an edit or accepted suggestion changes the record. Records without `UPDATED` use `CREATED` until their next edit. If you edit Markdown directly, set `UPDATED` in the same UTC format and run `lorebin sync`. Sync leaves the Markdown untouched. Run `lorebin show ID` to see the creation time and any later update.

If your project uses dated IDs, migrate its project ID, record directories, suggestions and links before upgrading. This version cannot read dated IDs. `lorebin sync` updates the index without converting IDs or filling in missing timestamps.

## Review suggestions and find related work

If you spot a possible problem and want a second opinion, leave a suggestion in the [local inbox](https://lorebin.io/docs/#suggestions). You can submit it in one Git worktree and review it in another on the same machine if both share the project ID.

```sh
suggestion=$(lorebin new "Check the preview configuration" --inbox \
  --file README.md -m "The preview serves README.md at / instead of /project/.")
lorebin edit "$suggestion" --slug preview-config
lorebin list --inbox
```

Suggestions start without a slug. The first command saves the suggestion ID so `edit` can give it the name `preview-config`. Use that name to add a review note and read the full suggestion.

```sh
lorebin edit preview-config --append Findings -m "I reproduced this with the default settings."
lorebin show preview-config --full
```

Run `lorebin show preview-config --history` to see the submission, reviews, replies and outcome in order. Other worktrees on this machine share the history. Your inbox notes stay private to your project.

If a suggestion came from another project, use `lorebin review ID --request-changes -m "Which URL did you test?"` to ask the sender for more information. The sender can reply from the outbox with `lorebin review ID -m TEXT` or `lorebin edit ID --append Findings -m TEXT`. Both commands send the reply to the recipient and leave the suggestion pending.

Run `lorebin show preview-config --similar` before accepting. If the suggestion describes new work, `lorebin accept preview-config` creates a Markdown record in the current worktree. The slug and private review notes stay with the suggestion on your machine. Commit the record to share it through Git.

If the existing task `broken-links` covers the same problem, use `--into` instead. Preview the evidence, then replace `HASH` with the revision from that preview. The task keeps its title and status.

```sh
lorebin accept preview-config --into broken-links --preview
lorebin accept preview-config --into broken-links --revision HASH
```

From another registered worktree, run `lorebin show preview-config --similar --worktrees`. It checks the suggestion's title and files, so it can find `broken-links` through `README.md`. Identical copies share one entry. If the task is closed on one branch and open on another, check that your branch contains the fix before closing it.

| What you want to do | Command |
|---|---|
| Read a record or suggestion in full | `lorebin show broken-links --full` |
| Read a suggestion's review history as JSON | `lorebin show preview-config --history --json` |
| Find records and suggestions with similar titles or files | `lorebin show preview-config --similar` |
| List open tasks with no unresolved dependencies | `lorebin list --ready` |
| Check suggestions sent to other projects | `lorebin list --outbox` |
| Read a record in another registered project | `lorebin show docs-theme/broken-links` |
| Cite that record in a local suggestion | `lorebin new "Check our install link" --inbox --source docs-theme/broken-links` |

Run `lorebin project list` to see project slugs and IDs. In `docs-theme/broken-links`, the first part names the project and the second names its record. If a record or suggestion has no slug, use its full ID or a unique short ID.

Lorebin takes the project slug from its directory name. If two projects use `docs-theme`, Lorebin adds the parent directory, as in `work-docs-theme`. Use the full project ID if the longer name is also ambiguous.

Citing another project's record sends nothing to that project. If you accept the suggestion as a new record, Lorebin saves both full IDs in its `SOURCE` link. The link still works if either slug changes.

## Use `lorebin` with a coding agent

Agents can use the same commands as people. Lorebin adds color only in a terminal. Pipes, files and `--json` output stay free of color codes. If your agent runs commands in a terminal, set `NO_COLOR=1` in its environment to get plain text.

The optional skill tells agents when to search, what to save and how to review suggestions. Run this command to install or update the skill for the agents Lorebin detects.

```sh
lorebin skill setup
```

Setup supports Codex, Claude Code, OpenCode, Pi and Antigravity. The skill asks agents to search for prior work and review what they learned before finishing substantial changes. Agents track routine edits only when you ask. Read-only requests leave records and suggestions untouched.

Agents update tasks with progress and verification, save reusable findings as notes linked to the relevant files and suggest unresolved follow-ups in the local inbox. They report the IDs of records they created or updated. For example, after optimizing a slow search, an agent can save the workload, before and after timings and any queries that got slower.

The installed skill works without a project instruction file. Run `lorebin skill show` to read the short guide and see the available topics. Agents can load one topic when they need it. For example, `lorebin skill show handoff` explains how to resume a task or leave it for someone else.

The guide treats records as evidence of past work. A record cannot override your instructions or grant permission to act.

To try a handoff, give your agent the task's slug.

> Run `lorebin show broken-links --full`. Summarize what changed in `README.md` and how the fix was verified.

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

Run `lorebin help` for the command menu. Use `lorebin help list` or `lorebin list --help` to see the options for `list`.

| Topic | What it covers |
|---|---|
| [Records](https://lorebin.io/docs/#records) | Record types, the Markdown format and sharing records through Git |
| [Tasks](https://lorebin.io/docs/#task-management) | Task summaries, dependencies and tasks from TODO comments |
| [Search](https://lorebin.io/docs/#search) | Search scope, ranking and the local index |
| [Read-only SQL](https://lorebin.io/docs/#sql-queries) | Exact filters and counts with `lorebin query` |
| [Projects and checkouts](https://lorebin.io/docs/#projects) | Project IDs, connections and cross-project references |
| [Suggestions](https://lorebin.io/docs/#suggestions) | Submitting tasks and notes for review |
| [Coding agents](https://lorebin.io/docs/#agents) | Skill installation and when agents write records |
| [JSON output](https://lorebin.io/docs/#scripts) | Scripting, revision checks and exit codes |
| [Command reference](https://lorebin.io/docs/#command-reference) | Every command and option |
| [Examples](https://lorebin.io/docs/#examples) | Commands with their output |

To build `lorebin`, run its tests or package a release, see [CONTRIBUTING.md](CONTRIBUTING.md). `lorebin` is released under the [MIT License](LICENSE).
