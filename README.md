# Lorebin

[Lorebin](https://lorebin.io/) is a command-line tool that helps developers and coding agents pick up unfinished work and find out why a decision was made. It stores tasks, notes, facts and rules as Markdown files in `.lorebin/` alongside your code. You can search them offline.

- **Share project memory** across sessions with Codex, Claude Code and other AI coding agents.
- **Debug recurring issues** by looking up past investigations, failed approaches and verified fixes.
- **Trace technical decisions** back to the reasons your team chose an implementation, dependency or setting.
- **Hand off unfinished work** to another developer or agent with your findings and a concrete next step.
- **Review code changes** alongside the decisions and constraints relevant to the diff.
- **Track experiments** by linking measurements to the conclusions they support or challenge.

## Install

On macOS or Linux, run these commands. On Windows, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell).

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
```

## Quick start

Try these examples in an empty directory.

```sh
lorebin project --init
```

### Save a finding

Suppose your CSV importer has 256 MiB of memory. Record what you learned from testing two batch sizes.

```sh
lorebin add "2,000 CSV rows exceed the 256 MiB memory budget" \
  --type fact --slug csv-memory \
  --evidence "1,000 rows used 192 MiB. 2,000 rows used 352 MiB."
```

### Link a decision to a task

Link the team's batch limit to the finding and create a task to implement it.

```sh
lorebin add "Limit CSV batches to 1,000 rows" \
  --type rule --slug batch-limit --link csv-memory \
  --rationale "Use the largest batch we tested that fit in 256 MiB."
lorebin add "Split large CSV imports into batches" \
  --type task --link batch-limit --next "Test an import with 1,001 rows."
```

### Explore dependencies

Run `lorebin` or `lorebin tree` to see each open goal with the tasks it requires underneath. Use `lorebin tree ID --type task` to focus on one goal. Add `--all` to include completed tasks. Use `lorebin list` for the inbox and recent records.

When several tasks require the same prerequisite, Lorebin expands it once. On other branches, the ID stays highlighted and the rest of the row is dim. Without color, the label is `[shared task]`. This also applies to `--brief`.

Use `lorebin tree --depth 0` for goals alone. In the task hierarchy, `--json` lists `.result.matches` by depth. Each row has a `record`, its `depth`, the link that led to it (`via`) and a `repeated` flag. Repeated rows count toward `--limit`. Check `.result.omitted` for the number of rows left out. Use `--quiet` to print each ID once.

Give `lorebin tree` any memory ID or slug to explore its links. For example, `lorebin tree batch-limit` shows which fact the rule assumes and which task implements it. Use `lorebin tree batch-limit --relation assumes --depth 1` to see only the rule and the facts it directly assumes.

### Pick up where you left off

Run `lorebin context` to resume the only open task. If several tasks are open, choose one with `lorebin context ID`. A memory ID or slug shows what depends on the memory and counts what supports it. Add `--all` to list everything. A question searches this checkout. Use `--file PATH` to find work and decisions associated with a file.

```sh
lorebin context
lorebin context batch-limit
lorebin context "CSV memory budget"
```

Pass current conditions such as `--context driver=2` to check the evidence. Use `--context tool.zig=VERSION` or `--context dependency.driver=VERSION` for recorded versions. Only a resolved decision supplies an approved value.

Use `lorebin context ID --json` with a task or accepted suggestion ID. Read `.result.work.checkpoint` for previous attempts, progress and the next step. Check `.result.issues` for blockers or changes since verification. An `incomplete` issue means the trace omitted records. Follow one direction further with `lorebin tree ID --follow reasons` or `lorebin tree ID --follow effects` and a larger `--limit`.

Reading a task leaves its claim unchanged. The response includes the active claim and prepares eligible commands in `.result.commands`. It never runs those commands. Use `--read-only` to prevent writes, including index updates. Inspecting another registered project with `lorebin context PROJECT/ID` also leaves the write commands empty.

## Temporal Memory Protocol

Lorebin uses the [Temporal Memory Protocol (TMP)](https://github.com/anoopkcn/temporal-memory-protocol/blob/f6207767f1bac95f89ac08abc801955f183d7e16/SPECIFICATION.md) to track how each record changes over time. If a later test shows that 2,000 rows now fit in memory, you can record that result and revisit the decision. The 1,000-row rule stays in effect until your team changes it.

The [documentation](https://lorebin.io/docs/#save) walks through the full example.
