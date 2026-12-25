# Lorebin

Lorebin helps you, your teammates and coding agents pick up unfinished work and find what the project has learned. It keeps both next to your code.

- **The overview shows ongoing work and new knowledge.** Run `lorebin list` in a terminal to preview Inbox and Records. Use `lorebin list --inbox` for all open tasks and incoming suggestions. Use `--inbox --status pending` for pending suggestions alone and `--outbox` for suggestions you sent.
- **Records hold project knowledge and completed work.** Run `lorebin list --records` to find past results, measurements and the reasons behind decisions.

Records are Markdown files in a `.lorebin/` directory. Lorebin works offline and needs neither Git nor a server. The [documentation](https://lorebin.io/docs/) walks through every step.

## Install

On macOS and Linux, the installer downloads the latest release, verifies its checksum and puts `lorebin` in `~/.local/bin`.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
lorebin --version
```

On Windows, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell). You can also [build Lorebin from source](CONTRIBUTING.md#build-lorebin-from-source).

### Existing projects

Each stored record starts its timeline with a `create` action. Every action names its `statement`. A task's `STATUS` must match its timeline, and each closure records a result. If your standalone project needs conversion, preview the changes with `lorebin sync --upgrade --dry-run`. Stop writers and back up the entire `.lorebin/` directory before running `lorebin sync --upgrade`. Check the result with `lorebin doctor`.

Upgrade shared hosts and clients together. The host uses `/v3/project`. CLI JSON version 3 uses `claim` and `claims` for queue entries and reports task progress under `workflow.state`. Update scripts that read `attempt` or `attempts` from queue replies.

Lorebin migrates queue state on the first writable open. Use the upgraded CLI for all writers in that checkout. Older versions can report `IndexFailed` after migration. Existing `a-` claim IDs remain valid. New claims use `c-`.

Every checkout needs `.lorebin/id`. Restore a missing ID from the same project before opening an existing checkout. `lorebin project --init` creates a new identity when the file is absent. Lorebin requires registry schema 9 and leaves older registries untouched.

## Quick start

Run this once in the root of a new project. An empty folder works too if you only want to try the examples.

```sh
lorebin project --init
```

If you cloned a project that already has a `.lorebin/` directory, run `lorebin sync` to build its search index.

### Choose a memory type

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="website/assets/memory-model-dark.svg">
  <img src="website/assets/memory-model-light.svg" width="824" alt="Rules, tasks, facts and notes, each with a timeline, linked to every other type and to itself by one verb">
</picture>

Use a **task** for something to do, a **note** for a single event or measurement, a **fact** for a conclusion or limit, and a **rule** for an approved choice. You can start with any type and link it to any other. All four can carry a message, structured data, context, evidence, links and a timeline.

Lorebin implements the [Temporal Memory Protocol (TMP)](https://github.com/anoopkcn/temporal-memory-protocol/blob/db25a227a9e7b9f4b3aab51ae83c436012cbeabe/SPECIFICATION.md) for the current project view. You can [review assessments, withdrawals, rule holds and task results](#review-evidence-and-decisions) on individual timelines.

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

Below the matches, `recall` lists up to three memories connected to them by links such as `assumes`, `implements` or `supports`. For example, a question that finds a rule can also show the fact it assumes and the note behind that fact. The Via line shows the link. Memories connected only by `source` are left out.

Check **Unmatched words** when a result covers the right topic. For example, if you ask about sending a Slack message when a task closes, the records might describe closing tasks but never mention Slack. A useful answer can also use different wording, such as "lift" for "elevator".

**Weak matches** warns when the records share too little of your question or appear to miss an important name or phrase. It leaves the matches in place. These checks apply to unfiltered text searches with at least four search words in projects with at least 32 records. JSON reports the warning in `.result.weak`. Local searches list unmatched words in `.result.unmatched` when there are any.

If useful evidence might be in a record nobody linked, try a second search using words from the top matches.

```sh
lorebin recall --local --expand "date test"
```

For example, the first match might mention a shared clock fixture. Lorebin can then find a note about that fixture even if the note never mentions the date test. Look for **Text lead** and the words that led to it. Read the record with `show ID --full` before drawing a conclusion.

`--expand` keeps the original matches and gives saved links priority. Linked memories and text leads together add up to three records. Only unfiltered local text searches support expansion. Lorebin skips the second search if too few words match. A warning about a missing name or phrase can still leave enough matching words to find leads. In JSON, each entry in `.result.leads` identifies the original match in `seed` and lists search words in `terms`. Use `--brief` to omit the extra passages.

Use `lorebin recall --broad "date test"` to include weaker matches. Add `--type fact` to narrow the results or `--titles` to see only IDs and titles. Before saving another fact, try `lorebin recall --similar "The date test passes alone"` to check for duplicates.

For large local searches, `recall` can reuse the order of the top matches. It reads the records again and checks the evidence each time. Lorebin keeps the ranking in `.lorebin/cache/` without saving the question or passages. A change to the indexed records invalidates the ranking. Run `lorebin sync` to enable reuse on an older index or to pick up edits made outside Lorebin. Use `--read-only` to prevent cache writes.

Run `lorebin list --records` to see the fact. This view includes saved notes, facts, rules and closed tasks. The terminal header shows all four counts, including zeros.

To edit the fact, pass its ID or a unique prefix to `lorebin edit`. For the example above, that would be `lorebin edit 86rv`.

### Track a task

`lorebin add` opens a task by default. Write down the next step and what you already tried so the next person can start where you stopped.

```sh
lorebin add "Fix the date test" --slug date-test \
  --next "Restore the time zone after the time zone test."
lorebin edit date-test --append Attempts --message "Clearing the test cache did not help."
```

Run `lorebin list` in a terminal to see the task in the overview. Inbox holds open tasks and incoming suggestions. Records holds closed tasks and current notes, facts and rules. Each group shows its 10 newest items by default. Use `--limit 30` to see up to 30 in each. The headings count every item by type before applying the limit. For example, an open task and a task suggestion together show as `2 tasks`. The suggestion becomes an open task when you accept it.

Each row shows a short ID, the type in brackets, the title and the slug if you set one. Suggestion IDs start with `s-` and draft IDs start with `d-`. By default, piping `lorebin list` shows up to 15 open tasks and incoming suggestions with full IDs. With `--inbox`, `--all`, `--quiet` or `--json`, you get every match unless you set `--limit`.

```text
Inbox  1 task · 0 notes · 0 facts · 0 rules
aqx8  [task]  Fix the date test · date-test

Records  0 tasks · 0 notes · 0 facts · 0 rules
```

For scripts, `lorebin list --inbox --json` returns one array in `.result` with open tasks and incoming suggestions sorted together. Use `lorebin list --json` for separate `.result.tasks` and `.result.suggestions` arrays.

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

By default, `finish` closes the task. It moves from Inbox to Records. Its ID and short name stay the same. Use `lorebin list --all` to see tasks, records, private drafts and all suggestions, including archived ones.

An editor or owner can cancel work on their implementation claim with `lorebin finish CLAIM --result cancelled`. Cancellation closes the task without requiring checks and wakes plans waiting for `--closed TASK`. A dependent task stays blocked until its prerequisite is completed or the dependency is removed. You cannot cancel a review claim or attach a commit or verification to a cancellation.

Read `.result.workflow.result` in `show TASK --json` for the outcome. A completed task reports `completed` and a cancelled task reports `cancelled`. Reopening a task clears that result. An imported closure with no known outcome reports `unknown`. It can trigger a plan waiting for closure. Only `completed` satisfies a prerequisite.

```sh
lorebin list --records --type task
lorebin show date-test --history
```

### Choose when to ask for review

Use `--inbox` with any task, note, fact or rule that needs approval before work starts or knowledge takes effect. Use `--review human` to ask someone to approve a task's result before it closes. Use `--draft` when you want to keep work in the current checkout without sending it for review, for example while a shared host is offline.

```sh
lorebin add "Check other tests for time zone leaks" --inbox
lorebin add "Audit the remaining date tests" --slug tz-audit --review human --require-check
lorebin list --needs-me
```

In a standalone project the suggestion appears in `list --inbox` and `list --needs-me`. In a shared project you can find your own suggestion in `list --outbox`. The audit is ready to claim. Its worker must report a passing test with `lorebin report CLAIM --check passed` before running `lorebin finish CLAIM`. Only then does the audit appear in `list --needs-me`.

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

After checking a memory yourself, record the conditions under which it held. Lorebin saves a hash of each file up to 4 MB, so it can tell when one changes. You can compare the conditions later for one record or find changed conditions across the checkout.

```sh
lorebin timeline socket-client --verify --tool zig=0.17.1
lorebin show socket-client --evidence --tool zig=0.18.0
lorebin doctor --tool zig=0.18.0
```

Recording a check leaves planned actions open. Use `timeline ID --complete ACTION` to finish a plan you started.

Use `.result.statement` from `timeline ID --json` to identify the published meaning a plan, assessment or review refers to. Tags, slugs and verification checks preserve it. Changing a claim and then changing it back creates a fresh statement, so an old plan stays stale. Pass `.result.record_revision` to `--revision` to reject a write after any intervening change, including timeline activity.

Commit the Markdown records and `.lorebin/id` with your code. After a pull, run `lorebin sync` to refresh the search index. Git does not share claims between worktrees. To coordinate multiple workers, use the same `--root DIR` for their queue commands or [join one host](https://lorebin.io/docs/#shared).

## Review evidence and decisions

Record a measurement as a note. Put the judgment about it on the fact's timeline. For example, an export that took nine days contradicts a one-week limit.

```sh
fact=$(lorebin add "Exports take at most a week" --type fact --subject export.time --context site=studio)
note=$(lorebin add "Export 24 took nine days" --type note --context site=studio)
review=$(lorebin timeline "$fact" --assess contrary --note "$note")
lorebin timeline "$fact" --context site=studio --json
```

Read `.result.assessments`. Each entry identifies both statements, the reviewer and a judgment of `consistent`, `contrary` or `inconclusive`. A current comparison reports whether it applies `here`, `elsewhere` or in an `unknown` scope. Revising, replacing or withdrawing either statement makes the comparison historical. If a reader lacks the observation, the standing can be `unavailable`. Check `reasons` to see what changed.

Reviewers can retract their own comparison with `lorebin timeline "$fact" --withdraw --assessment "$review"`. Owners can retract any comparison. An editor or owner can withdraw a note or fact with `timeline ID --withdraw`. Use `--reason TEXT` to explain the decision.

Evidence alone leaves the approved rule in force. A project owner can pause a rule and decide whether an exception may fall back to its base.

```sh
base=$(lorebin add "Keep originals for two weeks" --type rule --subject export.days --data '{"days":14}')
rule=$(lorebin add "Keep studio originals for a week" --type rule --subject export.days --context site=studio --extends "$base" --data '{"days":7}')
hold=$(lorebin timeline "$rule" --hold --fallback "$base" --reason "Review export 24")
lorebin resolve export.days --context site=studio --json
lorebin timeline "$rule" --release "$hold"
```

During the hold, `resolve` returns 14 days and identifies the authorizing action in `.result.fallbacks`. Releasing that exact hold restores seven days if the base approval is unchanged. Omitting `--fallback` requires review. Use `--fallback block` to prevent automatic selection even after the base changes. A substantive change to the base requires a fresh approval of the exception, even if the original value later returns. Only `.result.status == "resolved"` supplies a value.

An owner can permanently withdraw the rule with `timeline RULE --withdraw`. A withdrawal during a hold supplies its own fallback instructions. Publish a successor with `--supersedes` to replace a withdrawn memory. Use `list --records --all` to include withdrawn, paused and superseded records.

To check both sides of an assessment, pass `--revision HASH` for the fact and `--note NOTE@HASH` for the observation. Each hash is the corresponding `record_revision`. A stale hash rejects the write. For a rule, `--fallback BASE@STATEMENT` names the base approval bound to the exception. If that approval is obsolete, the hold still takes effect and resolution returns `review`.

### Read a saved revision

Use `lorebin timeline ID` to see the actions on one memory. Use `lorebin show ID --history` to list its saved revisions and `lorebin show ID --revision HASH --full` to inspect one of them.

An exact revision preserves the record's own links and actions. For example, a saved task can show that it required another task. It cannot tell you whether the other task was complete at that moment. With `--revision`, JSON reports `null` for unmet prerequisites, replacements and derived fact assessments where those fields appear. Omit `--revision` to evaluate them against the current project.

Standalone worktrees can have different sets of saved revisions. A shared project's host keeps the revisions it publishes. Lorebin does not reconstruct a past view of the entire project. Back up `.lorebin/state/` with the records to keep local revisions, including those of removed memories.

Saved revisions that cannot be interpreted appear under `archived` in `show ID --history --json`. Read their original Markdown with `show ID --revision HASH --format markdown`.

## Link memories and trace the impact of a change

Use `lorebin link SOURCE TARGET` to connect two memories. Lorebin picks the verb from their types. Order matters. If a batch limit relies on the importer holding an entire batch in memory, put the rule first.

```sh
lorebin add "The importer holds the entire batch in memory" --type fact --slug retained
lorebin add "Limit batches to 1,000 rows" --type rule --slug batch-limit --rationale "Keep peak memory below budget."
lorebin link batch-limit retained --dry-run
lorebin link batch-limit retained
```

The preview shows the verb `assumes`. The rule assumes the importer retains all the rows in a batch. Only the rule changes. Reversing the order would make a separate claim that the fact informed the decision. Use `lorebin unlink batch-limit retained` to remove the link and keep both memories.

Both commands accept IDs, unique prefixes and slugs. Use `--revision HASH` to reject a change if the source has moved on since you read it. In JSON, `.result.relation` gives the verb, `.result.properties` shows any link properties and `.result.changed` tells you whether Lorebin saved a change. Previews and repeated links leave the source unchanged.

### Read a trace

You can link a new memory as you create it. The task below implements the rule. If the importer starts streaming rows, start at the fact that changed to see which rule and task to review.

```sh
lorebin add "Split large imports" --link batch-limit
lorebin show retained --trace
```

**One step crosses one link.** The trace starts at the fact, at depth 0. The rule is one step away because it assumes the fact. The task is two steps away because it implements the rule. If you start at the rule instead, the fact and the task are both one step away.

By default, `--trace` follows the 16 typed relations in both directions. The tree shows each memory once, on the first shortest path to it. The arrow shows the saved direction. Read `→` from parent to child and `←` from child to parent. For example, `← implements` beside the task means the task implements its parent rule.

Start at the rule and choose which question to answer. The first command finds the fact behind the rule. The second finds the task that implements it.

```sh
lorebin show batch-limit --trace --follow reasons
lorebin show batch-limit --trace --follow effects
```

Lorebin uses the meaning of each link to decide which way to follow it. For example, `--follow reasons` goes from a rule to the fact it assumes, then to any notes that support the fact. `--follow effects` takes the reverse path. When one memory replaces another, reasons lead to the earlier memory and effects lead to the replacement.

Both modes follow `based-on` and `derived-from` citations. They show contradictions from either side.

When a memory has no typed link or specific citation in the chosen direction, Lorebin checks for general `source` citations. For reasons, it shows the memories cited. For effects, it shows the memories that cite this one. The branch stops there. Read those records before inferring a dependency. A general citation can just provide background.

If two paths reach the same memory, Lorebin prefers a path without a general citation, even when it takes more steps. These paths also get priority under `--limit`.

Add `--brief` for just the IDs, types and step counts.

```sh
lorebin show retained --trace --brief
```

```text
796ykrtnz09m          [fact]     Starting memory
│
└── bjfv7aw3enar      [rule]     1 step
    └── cy0en8z25kyn  [task]     2 steps
```

By default Lorebin follows up to two steps and shows up to 30 memories, including the starting memory. Use `--depth 1` for direct neighbors or `--depth 0` for the starting memory alone. Use `--limit N` to change how many memories appear.

Use `lorebin show retained --relation assumes` to find rules that assume the fact. With `--trace`, `--relation` filters every step and keeps any direction you chose. If evidence seems incomplete, try `--trace` alone to see typed links on both sides. Use `--trace --relation source` to follow chains of general citations.

Use `--quiet` for IDs only. With `--json`, each entry in `.result.matches` gives the memory's `depth` and the link that led to it in `via`. The starting memory has no incoming step. Read `via.source`, `via.relation`, `via.target` and any `via.properties` in the saved direction. Check `.result.omitted` to see how many memories fell outside the limit.

### Choose a verb

Run `lorebin link --help` for the defaults. Read from the source row to the target column.

| From / To | Rule | Task | Fact | Note |
| --- | --- | --- | --- | --- |
| Rule | extends | mandates | assumes | governs |
| Task | implements | requires | tests | produces |
| Fact | informs | guides | qualifies | explains |
| Note | assesses | prompts | supports | revisits |

For `extends`, `assumes`, `implements`, `requires`, `tests` and `revisits`, `--follow reasons` goes from the source to the target. For the other verbs it goes from the target to the source. Use `--follow effects` to reverse those directions. Replacement and contradiction flags take precedence over the verb.

A task that requires another task must wait for it to complete. Lorebin stores the prerequisite in the `REQUIRES` field and rejects cycles in task prerequisites, rule extensions and chains of replacements.

A rule that extends a broader rule on the same subject takes precedence when its narrower conditions match. Otherwise both rules apply. Such an exception needs the same data fields and value types as the rule it extends, so a script can read either answer from `resolve` the same way. Lorebin also compares the types inside nested objects and lists.

A fact **qualifies** another fact by adding a condition or limit. A note **revisits** an earlier observation, whether or not the results agree.

### Refine a link

| Command | Meaning |
| --- | --- |
| `lorebin link FACT OTHER_FACT --contradicts` | The facts conflict. You can discover the conflict from either fact. |
| `lorebin link NEW OLD --supersedes` | The new memory replaces the old one. Both must be notes, facts or rules of the same type with the same subject and conditions. |
| `lorebin link RULE FACT --constraint` | The rule assumes the fact as a limit it must respect. |
| `lorebin link NOTE FACT@STATEMENT` | The note supports that statement of the fact, even after a tag change or verification check. |

Flags update the existing link. A fact can both contradict and replace another fact. Use `lorebin link NEW OLD --contradicts --supersedes` to record both properties. Lorebin saves them in the order `+contradicts+supersedes` on a single `QUALIFIES` target. Use `lorebin unlink NEW OLD --supersedes` to clear just the replacement property. Use `lorebin unlink NEW OLD` to remove the whole link.

When creating a memory, pass the target after the flag, for example `lorebin add "Stay below the memory budget" --type rule --constraint retained`. Lorebin saves the property on the typed link. In Markdown that looks like `- ASSUMES: 796ykrtnz09m+constraint`.

Run `lorebin doctor` after editing records by hand. It reports standalone `CONTRADICTS`, `SUPERSEDES` and `CONSTRAINED-BY` fields and tells you which typed link can carry the property. Check both memory types before converting an old entry.

Keep citations separate when you only need to identify a source. For example, `lorebin link batch-limit based-on retained` cites the fact without asserting a new typed relation. If both links exist, use `lorebin unlink batch-limit based-on retained` to remove only the citation.

Use `lorebin link FACT based-on NOTE@HASH` to cite an exact revision. When the note changes, traces skip the newer revision. Read the original with `lorebin show NOTE --revision HASH`. If several citations match, use `lorebin unlink FACT based-on NOTE@HASH` to remove one pin.

When you save a subject, context key or planned action that differs by one letter from a known name, Lorebin saves it and prints a suggestion. For example, it asks whether `csv.row` should be `csv.rows`.

### Check project memory

Run `lorebin doctor` after merging branches, editing records by hand or changing a dependency. It checks the current checkout without changing records or opening tasks. Use `lorebin doctor --all` for the evidence and suggested next steps.

| Level | What to do |
| --- | --- |
| Fix | Repair invalid records, broken links, cycles or competing approvals in the same scope. These findings cause exit code 2. |
| Review | Investigate contradictions, possible duplicates, changed verification inputs or rules that conflict in a particular context. |
| Improve | Fill gaps such as facts without evidence, rules without a rationale or completed tests without results. |

For example, one fact might say that restarting clears the cache while another says that entries survive. If a link marks the contradiction, `doctor` shows both claims and any open task investigating both. Check that task before starting another. To investigate a new discrepancy, use `lorebin add "Test cache persistence across restarts" --link FIRST --link SECOND` with the two fact IDs. Record the observation and assess it against each claim. Completing the task alone leaves the contradiction open.

Lorebin groups current facts and open tasks with matching titles in the same scope. It groups notes by producer, run and event in the same scope. Review the evidence before deciding whether the records describe the same thing. To report a rule violation, link a note to the rule with `assesses` and set `--data '{"compliance":"violation"}'` on the note.

Use `--since REV` to focus on changed records, their direct connections and changed files, including local edits. With this filter a verification warning requires a changed input file. Omit the filter to check the whole project before accepting a merge.

During a two-branch Git merge, Lorebin compares the checkout with the common ancestor and both branch tips. It also checks a two-parent merge at `HEAD` while the project's records are clean. This can reveal that each branch withdrew a different copy of a claim or that no contrary observation still applies.

In JSON, `.result.merge` is `pending` or `committed` when Lorebin compared both branches. A value of `current` means it checked only the checkout. A value of `unavailable` means it could not complete the comparison. Lorebin needs a single common ancestor, matching project IDs and locally available records. It reads up to 16 MiB of distinct Git objects for the comparison.

`lorebin doctor --json` returns `.result.counts` and `.result.findings`. Each finding includes its level, kind, record IDs, reason, suggested action, evidence and linked investigations. For changed verification inputs, read the details in `.check`. The `--limit N` option caps the findings and keeps the full counts. If a record cannot be parsed, `.result.checks_deferred` is true. Fix the reported files and run the check again.

## Where to go next

The [documentation](https://lorebin.io/docs/) follows a CSV batch limit from the first measurement to the task that implements it.

| If you want to | Read |
| --- | --- |
| Decide what to save | [Memory types](https://lorebin.io/docs/#record-types) |
| Choose a link and its direction | [Relations](https://lorebin.io/docs/#relations) |
| Connect a measurement to a decision and a task | [Link four memories](https://lorebin.io/docs/#save) |
| Find what depends on an assumption | [Trace a decision](https://lorebin.io/docs/#trace) |
| Search by question, phrase or file | [Recall records and evidence](https://lorebin.io/docs/#find) |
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
| Machine-readable command list | `lorebin help --json` |
| Effects, requirements, flags and examples | `lorebin help claim --json` |
| Options and examples for one command | `lorebin claim --help` |
| Installed version | `lorebin --version` |

`lorebin help --json` lists commands and their effects under `.result.commands`. For one command, read `.result.options` for general flags and `.result.views` for flags that apply to a specific view. For example, `lorebin help show --json` lists `--depth` under `--trace`.

## Coding agents

Any coding agent that can run shell commands can use Lorebin. Setup installs a small [skill file](skills/lorebin/SKILL.md) for each agent it detects.

```sh
lorebin skill --setup
```

When an agent loads the skill, it runs `lorebin skill` to read the [guide](skills/lorebin/guide.md) bundled with the executable on its `PATH`. The guide explains when to search, what to save and when to ask you first. Upgrading Lorebin updates the guide automatically.

For Claude Code, Codex and Antigravity, setup also registers a hook that tells the agent when a project has records. Codex requires approval through `/hooks`. Use `--no-hook` to install just the skill. Pi and OpenCode get the skill alone.

Run `lorebin skill --status` to check the installed files and hooks. If a file is marked `outdated`, rerun `lorebin skill --setup`. Setup preserves local edits by default.

### Control agent writes

Set `LOREBIN_READ_ONLY=1` in the agent runner to block writes, including project setup, claims and policy changes. Use `--read-only` for one command. Reads use temporary storage if the index is missing. A pending write or expired shared snapshot may need an authorized writer to recover or sync first.

To permit selected operations, set `LOREBIN_ALLOW_WRITES` to a comma-separated list from `lorebin help COMMAND --json` under `.result.write_operations`. An empty list denies all writes. Read-only mode takes precedence. Without either setting, normal project permissions apply.

Set `LOREBIN_ALLOW_WRITES=add.inbox` in the runner to let the agent propose tasks, notes, facts and rules while reserving publication for a reviewer.

```sh
LOREBIN_READ_ONLY=1 lorebin show import-tail --json
LOREBIN_ALLOW_WRITES=claim,report lorebin claim import-tail --request-id import-1 --json
```

A restricted queue write needs a unique `--request-id`. Retry an uncertain write with the original ID, actor and arguments. Restricted record changes, including finish and reopen, require the current `--revision`. Use the task revision for a task approval or change request and include a request ID for either operation. The runner must control the environment and executable. These settings cannot constrain a shell that can unset them or edit files directly.

For a current task, `show`, `timeline` and `claim` expose `.result.available_actions` and `.result.blocked_actions` in JSON. Use the claim ID starting with `c-` for reports and completion. To recover it, find the task in the `.claims` array from `lorebin list --mine --json`. A retry returns the original receipt. Read the task again for live actions. On failure, `--json` writes a diagnostic to standard error with `error.code`, `error.exit_code`, `error.message`, `error.retryable` and `error.recovery`. Previews and duplicate matches remain on standard output.

### Use prepared commands

For an open task in the current project, `lorebin show TASK --handoff --json` returns argument arrays under `.result.commands`. Each entry is `null` when unavailable. The handoff respects the current actor, task state and runner permissions. It never grants permission to act.

| Entry | When to use it |
| --- | --- |
| `claim` | Take the named task when authorized. Read the claim ID from `.result.claim.id` in the reply. |
| `report` | Record an observed check on the active claim. Replace the single argument `passed\|failed` with `passed` or `failed`. |
| `finish` | Finish the active claim when authorized. Read a fresh handoff after reporting a required check, then verify the task state with `show`. |

Use the same project and actor. Pass each array element as one argument without shell evaluation. Save the exact command before sending it. Each handoff generates fresh request IDs. If a reply is lost, retry the saved command unchanged to recover the receipt. If the task revision has changed, review the new state before starting another write.

`report --json` returns the saved note in `.result`. The separate `.task_at_report` snapshot identifies the open task, task revision and claim at the time of the report. Reporting a passing check leaves the task open. Run the snapshot's `handoff` array to refresh the available commands. If the task has since closed, the handoff is unavailable. Use `lorebin show TASK --json` to verify its current status.

## Contributing

The [contributing guide](CONTRIBUTING.md) explains how to build Lorebin, run the tests and edit the website.

## License

Lorebin is available under the [MIT License](LICENSE).
