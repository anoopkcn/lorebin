# Lorebin

Lorebin helps you, your teammates and coding agents pick up unfinished work and find what the project has learned. It keeps both next to your code.

- **The overview shows ongoing work.** Run `lorebin list` to see open tasks and incoming suggestions. Use `lorebin list --inbox` for incoming suggestions alone and `lorebin list --outbox` for those you sent.
- **Records hold project knowledge and completed work.** Run `lorebin list --records` to find past results, measurements and the reasons behind decisions.

Records are Markdown files in a `.lorebin/` directory. Lorebin works offline and needs neither Git nor a server. The [documentation](https://lorebin.io/docs/) walks through every step.

## What does Lorebin add when an agent already has Git?

We gave two models the same six questions about past measurements. With Git alone, they got 4 of 12 answers right. With Git and Lorebin, they got all 12 right and used 73% fewer input tokens, including cached input. Some measurements were available only in Lorebin records.

Claude Sonnet 5.5 and GPT-6.1 Terra each answered 30 questions about Lorebin's repository. The table counts correct answers across both models with Git history alone, Lorebin records alone or both.

| Question type | Git | Lorebin | Both |
| --- | ---: | ---: | ---: |
| Measurements | 4/12 | 11/12 | 12/12 |
| Diff review | 19/20 | 19/20 | 20/20 |
| Investigation | 20/20 | 20/20 | 19/20 |
| Missing data | 8/8 | 8/8 | 8/8 |
| **All questions** | **51/60** | **58/60** | **59/60** |

For example, neither model could recover the results of a search experiment from Git alone. With the [saved measurements](.lorebin/records/ym9z4rjqnc83/RECORD.md), both found that a change to word matching removed 13 irrelevant results. They also found that six of 240 searches in a separate test still returned notes.

<details>
<summary>See the chart and the method</summary>

All 180 read-only sessions used Lorebin 0.16.2 and the same source files. The records-only checkout contained 137 historical records and a single Git commit. Each model tried each question once per setup. Every field of an answer had to be correct.

![Tasks passed, median calls, median seconds and input tokens for each model and setup](website/assets/project.svg)

The chart shows median calls and seconds for questions the model answered correctly in all three setups. Compare bars within one model and metric. The chart totals input tokens across all 30 questions, including cached input.

On the six measurement questions, the models used 2,060,997 input tokens with Git alone, 632,959 with Lorebin alone and 555,592 with both. These totals include cached input and unsuccessful attempts. On the other 24 questions, each model's input totals with records were within 16% of its total with Git alone.

You can [read the results by question](tests/benchmark/project/RESULTS.md), [inspect individual sessions](tests/benchmark/project/results.json) or [repeat the comparison](tests/benchmark/project/README.md). An [earlier 24-session comparison](tests/benchmark/history/RESULTS.md) also tested code changes.

</details>

## Install

On macOS and Linux, the installer downloads the latest release, verifies its checksum and puts `lorebin` in `~/.local/bin`.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
lorebin --version
```

On Windows, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell). You can also [build Lorebin from source](CONTRIBUTING.md#build-lorebin-from-source).

## Quick start

Run this once in the root of a new project. An empty folder works too if you only want to try the examples.

```sh
lorebin project --init
```

If you cloned a project that already has a `.lorebin/` directory, run `lorebin sync` to build its search index.

### Choose a memory type

Use a **task** for something to do, a **note** for a single event or measurement, a **fact** for a conclusion or limit, and a **rule** for an approved choice. All four can carry a message, structured data, context, evidence, links and a timeline.

### Save a fact

Suppose a date test fails when you run the full suite, and passes when you run it alone. Save that before you move on. Lorebin prints the ID of the new record.

```sh
lorebin add "The date test passes alone" --type fact --file tests/date.zig \
  --message "It fails only when the whole suite runs."
```

In a later session, ask about the problem in your own words.

```sh
lorebin recall "date test"
```

```text
86rvt6tmrj5c  [fact]
  Title:            The date test passes alone
  Passage:          It fails only when the whole suite runs.
  Verification:     Unverified
  Path:             .lorebin/records/86rvt6tmrj5c/RECORD.md:8
```

Run `lorebin list --records` to see the fact. This view includes saved notes, facts, rules and closed tasks. The terminal header shows all four counts, including zeros.

To edit the fact, pass its ID or a unique prefix to `lorebin edit`. For the example above, that would be `lorebin edit 86rv`.

### Track a task

`lorebin add` opens a task by default. Write down the next step and what you already tried so the next person can start where you stopped.

```sh
lorebin add "Fix the date test" --slug date-test \
  --next "Restore the time zone after the time zone test."
lorebin edit date-test --append Attempts --message "Clearing the test cache did not help."
```

Run `lorebin list` to see the task in the overview. Text output shows the first 15 rows by default. Use `--limit 30` to see more. The header counts all open tasks and incoming suggestions by type before applying the limit. For example, an open task and a task suggestion together show as `2 tasks`. The suggestion becomes an open task when you accept it.

Each row shows a short ID, the type in brackets, the title and the slug if you set one. Suggestion IDs start with `s-` and draft IDs start with `d-`. Piping the output preserves full IDs. `--quiet` and `--json` return all matches unless you set `--limit`.

```text
1 task · 0 notes · 0 facts · 0 rules

aqx8  [task]  Fix the date test · date-test
```

Anyone working in this project can use the task's short name, `date-test`, to read the handoff.

```sh
lorebin show date-test --handoff
```

```text
aqx8vpy6ngfh  [open task]
  Title:            Fix the date test
  Slug:             date-test
  Attempts:         Clearing the test cache did not help.
  Next step:        Restore the time zone after the time zone test.
```

Use `lorebin list --ready` to see which tasks can start. Claim the task, make the change and run the test. Once you verify the fix, replace `CLAIM` with the claim ID that `claim` printed.

```sh
lorebin claim date-test
lorebin finish CLAIM --message "The date test now restores the time zone."
```

By default, `finish` closes the task. It leaves the overview and appears in records. Its ID and short name stay the same. Use `lorebin list --all` to see tasks, records, private drafts and all suggestions, including archived ones.

```sh
lorebin list --records --type task
lorebin show date-test --history
```

### Choose when to ask for review

Review is optional. Use `--inbox` to ask for approval before work starts or knowledge takes effect. Use `--review human` to ask someone to approve a task's result before it closes.

```sh
lorebin add "Check other tests for time zone leaks" --inbox
lorebin add "Audit the remaining date tests" --slug tz-audit --review human --require-check
lorebin list --needs-me
```

The suggestion appears in `list --inbox` and `list --needs-me` as soon as you create it. The audit is ready to claim. Its worker must report a passing test with `lorebin report CLAIM --check passed` before running `lorebin finish CLAIM`. Only then does the audit appear in `list --needs-me`.

Read the submitted result with `lorebin show tz-audit --full`. Run `lorebin accept tz-audit` to approve it or `lorebin review tz-audit --request --message "Check Windows too."` to return the same task for changes. You can also [require an independent review](https://lorebin.io/docs/#task-review) by another worker.

### Save a rule

When the team settles on a fix, save a rule with the reason for the decision.

```sh
lorebin add "Run tests in UTC" --type rule \
  --rationale "A fixed zone keeps test order stable."
```

### Plan a check

A compiler upgrade can change an assumption behind a fact. Save the version the fact applies to and plan a check for the next change.

```sh
lorebin add "The socket client needs a workaround" --slug socket-client --type fact \
  --context tool.zig=0.17.1 --data '{"transport":"unix"}' \
  --message "Check whether the standard client can send a request over a Unix socket."
lorebin timeline socket-client --plan verify --changed tool.zig
lorebin list --needs-me --tool zig=0.18.0
```

The check appears when the supplied version differs from the saved one. A missing version leaves it waiting. Lorebin never runs the saved command. Use `lorebin timeline socket-client` to see past, active and planned actions.

After checking a memory yourself, record the conditions under which it held. You can compare them later for one record or find changed conditions across the checkout.

```sh
lorebin timeline socket-client --verify --tool zig=0.17.1
lorebin show socket-client --evidence --tool zig=0.18.0
lorebin doctor --stale --tool zig=0.18.0
```

Recording a check leaves planned actions open. Use `timeline ID --complete ACTION` to finish a plan you started.

Commit the Markdown records and `.lorebin/id` with your code. After a pull, run `lorebin sync` to refresh the search index. Git does not share claims between worktrees. To coordinate multiple workers, use the same `--root DIR` for their queue commands or [join one host](https://lorebin.io/docs/#shared).

## Link memories and trace the impact of a change

Use `lorebin link SOURCE TARGET` to connect two memories. Lorebin picks the verb from their types. Order matters. If a batch limit relies on the importer holding an entire batch in memory, put the rule first.

```sh
lorebin add "The importer holds the entire batch in memory" --type fact --slug retained
lorebin add "Limit batches to 1,000 rows" --type rule --slug batch-limit --rationale "Keep peak memory below budget."
lorebin link batch-limit retained --dry-run
lorebin link batch-limit retained
```

The preview shows the verb `assumes`. The rule assumes the importer retains all the rows in a batch. Only the rule changes. Reversing the order would make a separate claim that the fact informed the decision. Use `lorebin unlink batch-limit retained` to remove the link and keep both memories.

Both commands accept IDs, unique prefixes and slugs. Use `--revision HASH` to reject a change if the source has moved on since you read it. In JSON, `.result.relation` gives the verb and `.result.changed` tells you whether Lorebin saved a change. Previews and repeated links leave the source unchanged.

You can also link a new memory as you create it. The task below implements the rule. If the importer starts streaming rows, follow the impact of the change from the fact through the rule to the task.

```sh
lorebin add "Split large imports" --link batch-limit
lorebin show retained --impact
lorebin show batch-limit --explain
lorebin show retained --relation assumes
```

`--impact` follows a change. `--explain` follows the reasons behind a memory. Each trace shows the first link that reached each memory in its original direction. Use `--depth` to limit the number of steps. Use `--relation` on its own for direct neighbors in either direction.

### Choose a verb

Run `lorebin link --help` for the defaults. Read from the source row to the target column.

| From / To | Rule | Task | Fact | Note |
| --- | --- | --- | --- | --- |
| Rule | overrides | mandates | assumes | governs |
| Task | implements | requires | tests | produces |
| Fact | informs | guides | contradicts | explains |
| Note | assesses | prompts | supports | corroborates |

A task linked to another task must wait for the target to close. Lorebin rejects prerequisite cycles. A rule can override another rule only on the same subject under narrower conditions.

Supply a verb when you mean something else. For example, `lorebin link batch-limit based-on retained` records a citation. If both links exist, use `lorebin unlink batch-limit based-on retained` to remove only the citation. A note can dispute a task's result with `lorebin link NOTE contradicts TASK`.

Use `lorebin link FACT based-on NOTE@HASH` to cite an exact revision. When the note changes, traces skip the newer revision. Read the original with `lorebin show NOTE --revision HASH`. If several citations match, use `lorebin unlink FACT based-on NOTE@HASH` to remove one pin.

### Review links and evidence

`lorebin doctor` reports invalid links and cycles in prerequisites or replacements. Add `--advice` to find facts without evidence, rules without rationales and closed test tasks without results. A fact counts as tested when it has a recorded verification or a closed task linked to it with `tests`.

Advice also flags rules that assume superseded facts, contradictions between current facts and reported violations. To report a violation, link a note to the rule with `assesses` and set `--data '{"compliance":"violation"}'` on the note.

`lorebin doctor --advice --json` returns structural problems in `.result.issues` and suggestions in `.result.advice`. Only structural problems cause exit code 2. Reviewing advice leaves records unchanged.

## Where to go next

The [documentation](https://lorebin.io/docs/) follows a CSV batch limit from the first measurement to the task that implements it.

| If you want to | Read |
| --- | --- |
| Decide what to save | [Memory types](https://lorebin.io/docs/#record-types) |
| Choose a link and its direction | [Relations](https://lorebin.io/docs/#relations) |
| Connect a measurement to a decision and a task | [Link four memories](https://lorebin.io/docs/#save) |
| Find what depends on an assumption | [Trace a decision](https://lorebin.io/docs/#trace) |
| Search by question, phrase or file | [Search and recall](https://lorebin.io/docs/#find) |
| Order tasks, claim them and close them | [Track a task](https://lorebin.io/docs/#tasks) |
| Look up a setting or add an exception | [Apply a rule](https://lorebin.io/docs/#decisions) |
| See what is known about a file, a line or a diff | [Review code changes](https://lorebin.io/docs/#before-change) |
| Find results that need another check after an upgrade | [Check the evidence](https://lorebin.io/docs/#retest) |
| Give several machines one task queue | [Share a task queue](https://lorebin.io/docs/#shared) |
| Search another project, or send it a fact | [Connect projects](https://lorebin.io/docs/#connect) |
| Ask for review before a record takes effect | [Review suggestions](https://lorebin.io/docs/#suggestions) |

## Command help

Each command uses flags for related actions. For example, `lorebin claim TASK` takes a task, `lorebin claim CLAIM --renew` extends the claim and `lorebin claim CLAIM --release` returns the task to the queue.

| What you need | Run |
| --- | --- |
| Project mode, actor, open tasks and claims | `lorebin project --status` |
| Everyday commands | `lorebin --help` |
| All commands and options | `lorebin --help --all` |
| Options and examples for one command | `lorebin claim --help` |
| Installed version | `lorebin --version` |

## Coding agents

Any coding agent that can run shell commands can use Lorebin. The optional [skill](skills/lorebin/SKILL.md) explains when to search, what to save and when to ask you first. Setup installs the guide for each agent it detects.

```sh
lorebin skill --setup
```

For Claude Code, Codex and Antigravity, setup also registers a hook that tells the agent when a project has records. Codex requires approval through `/hooks`. Use `--no-hook` to install just the guide. Pi and OpenCode get the guide alone.

Run `lorebin skill` to read the bundled guide or `lorebin skill --status` to check which guides and hooks are installed.

## Contributing

The [contributing guide](CONTRIBUTING.md) explains how to build Lorebin, run the tests and edit the website.

## License

Lorebin is available under the [MIT License](LICENSE).
