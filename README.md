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

### Pick up where you left off

Find tasks you can start, search for the memory budget and trace the batch limit back to the test results.

```sh
lorebin list --ready
lorebin recall "CSV memory budget"
lorebin show batch-limit --trace
```

## Temporal Memory Protocol

Lorebin uses the [Temporal Memory Protocol (TMP)](https://github.com/anoopkcn/temporal-memory-protocol/blob/db25a227a9e7b9f4b3aab51ae83c436012cbeabe/SPECIFICATION.md) to track how each record changes over time. If a later test shows that 2,000 rows now fit in memory, you can record that result and revisit the decision. The 1,000-row rule stays in effect until your team changes it.

The [documentation](https://lorebin.io/docs/#save) walks through the full example.
