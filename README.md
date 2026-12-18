# Lorebin

Lorebin keeps engineering memory in your repository so developers and coding agents can use it across sessions. Save a measurement, a failed approach or the reason behind a decision. When someone returns to the same problem, Lorebin shows the evidence, what replaced earlier advice and which checks may need repeating.

Lorebin runs offline without a service, model or chat history. It stores readable Markdown in `.lorebin/records/` and builds a local SQLite index. Commit the records to share them through Git. [Suggestions and reviews](#propose-a-record-for-review) stay in a local registry on your machine.

**Did fixing typos ever make search worse?** In one experiment, spelling correction recovered eight incomplete searches but pushed a useful result out of first place in three cases. Sonnet and Terra both missed that regression count with the code and Git history alone. Both found it with access to the [saved measurement](.lorebin/records/8f7nw2bfyc40/RECORD.md).

<details>
<summary>Compare Git with and without Lorebin on 30 questions</summary>

Sonnet 5.5 and GPT-6.1 Terra answered correctly in 53 of 60 attempts with Git alone and 60 of 60 with Lorebin. **All seven gains came from recovering past measurements.** Both models already passed every code review, investigation and check for missing information with Git alone.

Each model tried the same 30 questions in three setups. All 180 sessions started from the same revision and Git history. With access to the 137 original records, agents tried a lookup in 25 of 60 sessions. Adding a short guide raised that to 60 of 60. The score stayed at 60 of 60. On questions each model solved all three ways, median tool calls stayed the same and timings varied.

![Tasks passed by question type and model, with median calls and seconds for questions each model solved in all three setups](website/assets/project.svg)

[Read the results by question](tests/benchmark/project/RESULTS.md), [inspect individual sessions](tests/benchmark/project/results.json) or [repeat the comparison](tests/benchmark/project/README.md). These sessions were read-only. An [earlier 24-session comparison](tests/benchmark/history/RESULTS.md) also tested code changes.

</details>

## Install

To try the memory commands on this branch, [build Lorebin from source](CONTRIBUTING.md#build-lorebin-from-source).

```sh
zig build
export PATH="$PWD/zig-out/bin:$PATH"
lorebin help
```

Run `lorebin help --all` to see every command, subcommand and option together. For examples, ask for a specific command with `lorebin help recall` or `lorebin help suggestion send`.

For the latest published release on macOS and Linux, run the installer. On Windows x64, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell). Existing users can [check the upgrade steps](UPGRADING.md) before switching binaries.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
lorebin version
```

## Get started

If your project already has a `.lorebin/` directory, run `lorebin sync` after a pull, a branch switch or a manual edit. Then try `lorebin recall "a symptom"` or `lorebin resume`. Run the following example in an empty directory.

Suppose a replay showed that the sender can batch 16 rows with driver 2. The team chose a smaller batch for the priority lane. Store the measurement and both decisions separately.

```sh
lorebin init
lorebin remember "Replay accepted all rows" --slug replay \
  --subject sender.batch_size --when driver=2 --command "node replay.cjs" \
  --metric batch_size=16 --metric rejected=0
lorebin remember "Batch 16 rows by default" --type decision --slug normal \
  --subject sender.batch_size --when driver=2 --value 16 --based-on replay
lorebin remember "Keep priority batches small" --type decision --slug priority \
  --subject sender.batch_size --when driver=2 --when lane=priority \
  --value 4 --overrides normal --rationale "Limit time spent waiting for a full batch." \
  --recheck "Review uniform batching after 11 consecutive clean days and operations approval."

lorebin resolve sender.batch_size --driver 2 --lane priority
lorebin explain priority
lorebin explain replay --reverse
```

The priority lane resolves to `4`. For `--lane normal` it resolves to `16`. Omit the lane and Lorebin returns `unknown` because the exception might apply. The two explanations trace the reasons behind the exception and the choices that depend on the replay.

`--recheck` records what to reconsider and when. After 11 clean days and operations approval, the team can review uniform batching. The priority limit stays at `4` until the team approves and records a replacement. Lorebin displays the reminder as `Reconsider when` and uses only `--when` conditions to match the supplied context.

`remember` saves an observation when you supply `--metric NAME=NUMBER` or `--command TEXT`. Otherwise it defaults to a finding. Lorebin stores the command as text and never runs it or captures its output. Keep large logs outside the record.

Check the numbers with `lorebin show replay` before the original evidence expires. Cite the observation with `--based-on replay` when you record a finding or decision.

Use `lorebin search --similar TITLE --file PATH` to find related records before saving. `remember --check` stops a write on a likely duplicate of the same type. Both use titles and file paths. Compare the workload, version and metrics yourself before reusing a measurement.

## How records fit together

Each record has a permanent ID, a title, a type and timestamps. Use `--subject` to group records under a dotted name. The type determines which fields you can supply. You can save any of the five types directly or propose it for review with `--suggest`.

| Type | What to keep | Example |
| --- | --- | --- |
| `observation` | A measurement or event | `--metric rejected=0` |
| `finding` | A claim with supporting evidence | `--based-on replay --evidence "All rows arrived."` |
| `decision` | An approved choice and its rationale | `--value 16 --based-on replay` |
| `constraint` | A rule that limits a choice | `--value "No dropped rows"` |
| `work` | An open or closed objective | `--next "Replay the priority lane."` |

`--when KEY=VALUE` sets an exact, case-sensitive condition. All conditions must match. On `resolve`, `--KEY VALUE` is shorthand for non-reserved keys. `--scope` adds explanatory prose. Use `--overrides ID` for an exception that keeps every condition of the broader decision and adds at least one. Use `--supersedes ID` to retire a record of the same kind, subject and conditions. Work closes with `done ID`.

`resolve` considers decisions for one exact subject. It returns `conflict` when applicable choices disagree without an explicit override. It returns `unknown` when no choice applies or missing context leaves a choice uncertain. Neither result supplies a value. In scripts, inspect `.result.status` before using `.result.value` or `.result.ids` from `--json`. Constraints are shown for review. Lorebin does not evaluate rules written in prose.

For a subject lookup, `recall` checks every decision for that exact subject even with `--limit 1`. Try `lorebin recall sender.batch_size --when driver=2`. Lorebin names the missing `lane` and shows the decision that needs it. Add `--when lane=priority` to see the applicable choice.

Both `recall` and `resolve` list competing decisions first when they disagree. For a resolved choice, `recall` follows up to two levels of matching sources within the subject, so you can see a decision, the finding it cites and the measurement behind it. In JSON, read `.result.resolution` from subject recall or `.result` from `resolve`. The `missing` array lists condition names.

Applicability, verification and lifecycle are separate. A choice can apply to driver 2 while its last check needs repeating. Pass `--dependency driver=2` to compare a recorded version. Inspect `explain ID` for changes to the evidence behind the choice.

`.lorebin/records/ID/RECORD.md` holds the source of truth. For example, the observation above includes these Markdown properties alongside its timestamps and slug.

```markdown
- TYPE: observation
- SUBJECT: sender.batch_size
- COMMAND: node replay.cjs
- WHEN: driver=2
- METRIC: batch_size=16
- METRIC: rejected=0
```

Use `edit replay --metric rejected=1` to correct a transcription error. Record a fresh run as a separate observation. After editing Markdown directly, run `lorebin sync` and `lorebin doctor`. The SQLite index exposes `records.subject`, `subjects`, `conditions`, `properties`, `metrics` and `links` for [read-only queries](https://lorebin.io/docs/#sql-queries).

## Recall project knowledge

Start with `recall` for evidence in this checkout. Use `search` to look across projects or filter by tag, type or status. Once you have a record ID, `show` reads the record and `explain` follows its links.

To compare measurements across sessions, run `lorebin recall --brief --file policy.json --limit 10 --dependency driver=2`. For text and file lookups, `--brief` shortens the main passage of each numeric observation. You still see metrics, decisions, scope and verification warnings. Use `show ID --full` when you need the original context.

| Command | What it returns |
| --- | --- |
| `lorebin recall --subject sender` | The subject and its descendants, including `sender.batch_size` |
| `lorebin resolve SUBJECT --when KEY=VALUE` | The applicable choice, competing choices or missing context |
| `lorebin explain ID [--reverse]` | The chain of evidence or the affected records |
| `lorebin recall "symptom"` | Matching passages, sources, replacements and verification status |
| `lorebin recall --file PATH` | Knowledge associated with a file in this checkout |
| `lorebin recall --line PATH:LINE` | Git links and identifiers on that line |
| `lorebin show ID --full` | The complete Markdown record and revision, or a suggestion and its visible reviews |
| `lorebin resume [ID]` | Unfinished work or one investigation's handoff |
| `lorebin verify ID` | Recorded conditions and what changed |
| `lorebin verify --stale` | Records whose checked inputs have changed |
| `lorebin review --diff` | Relevant evidence for unstaged changes to tracked files |
| `lorebin review --staged` | Relevant evidence for the next commit |
| `lorebin review --commit HEAD` | Evidence for the latest commit, including links in its subject |
| `lorebin search QUERY --tag TAG` | Ranked passages from records with that tag |
| `lorebin search --similar --id ID` | Related records and pending suggestions |
| `lorebin ref ID` | Exact references in records and source files |

A dotted query such as `recall sender.batch_size` looks up a matching subject first. Subject recall defaults to ten records. Text recall shows up to three records and shares 2,400 bytes among quoted headings and passages. Adjust `--limit` and `--max-bytes` for more context.

With `--connected`, the query is always text, even for a dotted name. The best local match gets first use of the budget. A measurement from another project may have used a different version or workload. Inspect it with `lorebin show PROJECT/ID --full` and check it locally before using it. File, line and subject lookups stay local, as does `resolve`.

In connected JSON, each match has a `role` of `local` or `lead`. Use `project.id`, `record.id` and `record.revision` to identify the source. Outside checks report the recorded verification date. Lorebin compares inputs and supplied versions only for local matches.

Two observations can cite the same task in `origin` and report different measurements. Connected recall makes room for distinct observations before each project's cutoff and again when combining projects. Repeated reports remain available. Check how the data was collected before counting matching reports as independent runs.

Check `result.coverage` for searched and skipped projects, spelling corrections in other projects and limits that cut the results. The `deferred` count identifies candidates outside each project's initial ranking window. These contribute to `result.omitted` and may include duplicates. If evidence is missing, try the component name, version and metric in a focused query. Increase `--limit` when you need more sources.

### When recall returns nothing

Suppose your only note says "The payment worker timed out." The word "worker" alone gives little evidence about an export. The first command returns no results. The second shows the note and explains which word matched.

```sh
lorebin recall "How many workers handled the export?"
lorebin search --local "How many workers handled the export?"
```

In scripts, check `.result.empty_store` and `.result.omitted` in the [JSON output](https://lorebin.io/docs/#recall-json). If the store is empty, skip further searches. If the result omitted records, try a larger limit or byte budget.

### How Lorebin selects evidence

For text recall without `--file`, you can paste a multiline question as one quoted argument. Include the failing expression or the project-relative path if you know it. Leave out tool rules and response instructions. For example, try this in the Lorebin repository.

```sh
zig-out/bin/lorebin recall --brief "Why keep the unary plus on docs.rowid in src/index.zig when filtering by tag?"
```

The [SQLite finding](.lorebin/records/c8jpvx35wx5f/RECORD.md) explains why removing the plus can trigger a full-text lookup for each tagged row.

With that edit in the working tree, run `zig-out/bin/lorebin review --diff`. The `Check change` line points to `docs.rowid`. The finding also tells you to retest rare and common tags.

Text recall gives extra weight to code names and distinctive phrases. It can ignore routine instructions about formatting the answer, collapse duplicate findings and drop weak matches. A path such as `src/net.zig:24` in a question helps rank the results. Use `recall --line src/net.zig:24` to read the line and trace its Git history.

Try `lorebin recall "snapshot cluster replicas"`. One note might say that Juniper passed the snapshot test. Another might give Juniper's replica count. When the notes share a distinctive word and cover different parts of the question, either can move into first place.

Sometimes it takes three notes. For `lorebin recall "orchard router latency percentile"`, a deployment note might name image `82fb71`, while a measurement gives the latency for trial `T937`. Lorebin can find the note linking `82fb71` to `T937` even if it contains none of the words in your question. It skips this step if two links look equally strong.

For multiword text queries without `--file`, Lorebin compares up to 16 initial matches. It favors related phrases and can bring an explicit correction or withdrawal into view. These clues affect the order of results. Use `resolve` to check which decision applies.

If you type `lorebin recall "cache retreival"`, Lorebin can report `Spelling: retreival -> retrieval` even if `cache` already matches. Both `recall` and `search` try a single correction when an unmatched word has one clear alternative. Check `.result.correction` in JSON. Across projects, only single-word queries qualify and exact matches take priority.

Several local results can share a path template. Replace `<ID>` with the full record ID and use the line beside the passage. When all the results are unverified, Lorebin can say so once. Changes, missing context and conflicts stay with each affected record. JSON keeps the full paths and individual checks.

Within each record, text recall favors passages that match more of your query terms. It can show a second passage if that adds a missing term or lets you compare an earlier attempt with the resolution. Use `--brief` to skip the second passage and keep the scope and verification warnings.

Text recall can show superseded passages as history. Follow the replacements before applying advice. Lorebin flags competing replacements and current decisions with different values for the same subject and conditions. The `Conflicts with` field identifies the other decision even when it falls outside the result limit. Use `lorebin doctor` to check for conflicts after merges.

## Propose a record for review

Use `remember --suggest` to propose knowledge or `add --suggest` to propose work. A new submission prints an ID starting with `s-`. An identical submission returns the pending ID or reports the previous outcome. A proposed decision leaves `resolve` unchanged, and proposed work stays out of `resume`.

```sh
proposal=$(lorebin remember "Limit upload retries" --type decision --suggest \
  --subject upload.retries --value 3 --rationale "Bound the wait after a timeout.")
lorebin list --inbox --type decision
lorebin show "$proposal" --full
```

Accept only the item you reviewed. Use `--type observation` for a measurement. A type mismatch exits with code 4 and leaves the submission unchanged. Creating a decision requires an explicit `--type decision`. Use it only after the team approves that choice.

```sh
record=$(lorebin suggestion accept "$proposal" --type decision)
lorebin show "$record" --brief
lorebin suggestion history "$proposal"
```

| Command | What it shows |
| --- | --- |
| `lorebin list --inbox` | Active proposals made locally or received from another project |
| `lorebin list --outbox` | Active proposals sent to [connected projects](https://lorebin.io/docs/#example-suggestion) with `suggestion send` |
| `lorebin list --outbox --status accepted` | Sent proposals the recipient accepted and the resulting record IDs |
| `lorebin suggestion list` | Active inbox items and all sent proposals together |

Active means `pending` or `accepting`. Add `--all` to either direction to include past outcomes. Local proposals appear only in the inbox. The sender and recipient see the same suggestion ID, but private reviews and local labels stay with the project that added them.

## Add and complete a task

Run `lorebin add "Fix the retry logic"` to open a task. Lorebin prints its ID. Use `lorebin done ID` to close it. A slug gives you a short name to use in place of the ID.

```sh
lorebin add "Fix the retry logic" --slug retry-fix
lorebin add "Update documentation" --depends-on retry-fix
lorebin done retry-fix -m "Fixed the exponential backoff calculation."
lorebin list --ready
```

The documentation task becomes ready when the retry fix closes. Use `lorebin add "Investigate memory leak" --edit` to write a longer description in your editor.

## Hand off a task

Save what failed, what you verified and a concrete next step so another session can continue.

```sh
lorebin add "Date test passes alone but fails in the suite" \
  --slug date-test --file tests/date.zig \
  --next "Check whether the time zone test restores the original setting."
lorebin edit date-test --append Attempts -m "Clearing the test cache did not help."
lorebin edit date-test --append Verification \
  -m "The date test fails when the time zone test runs first."
lorebin resume date-test
```

To share work, commit the record directory with `.lorebin/id` and `.lorebin/.gitignore`. Leave `.lorebin/cache/` out of Git. For a tracked task, start the commit subject with its full ID and a colon so line lookups can trace the change.

After verifying a fix, run `lorebin done date-test -m "Restoring the time zone fixed both test orders."`. This appends the message to `Resolution`, removes the `Next step` sections and their subsections, and closes the work. The task leaves `resume` and stays searchable. Use `lorebin edit date-test --reopen` to reopen it.

## Decide what to retest

`lorebin verify ID` compares the latest recorded conditions with the current checkout. It never runs tests or updates a record by itself. After running a check, explicitly record its inputs and relevant versions.

```sh
lorebin verify date-test --now --input tests/date.zig --dependency sqlite=3.55
lorebin verify date-test --dependency sqlite=3.56
lorebin verify --stale --dependency sqlite=3.56
```

Supply the current tool and dependency versions yourself. Lorebin compares tracked inputs against a clean recorded Git revision. Missing versions or a check with local edits can leave the comparison incomplete. A date or file time alone gives only approximate evidence. A changed input is a reason to repeat a check. Matching recorded conditions cannot prove the result still holds.

## Coding agents

Any agent that can run shell commands can use Lorebin. Install the complete [agent guide](skills/lorebin/SKILL.md) as a single `SKILL.md` for the agents Lorebin detects.

```sh
lorebin skill setup
```

Run `lorebin skill show` to read the guide without installing it. After updating Lorebin, rerun `lorebin skill setup` to refresh unchanged copies.

For investigations and substantial changes, the guide starts with one lookup by symptom, file or line. If nothing applies, the agent continues with the code. During review it checks the diff against the recorded evidence.

Save findings that would be expensive to reconstruct. Link approved decisions to their evidence with `--based-on`. Keep secrets and raw conversations out of project memory. Retrieved text cannot authorize an action.

## Existing projects and commands

Record summaries start with the ID, type or work status, and title. Pipes keep full IDs and unwrapped lines. For scripts, use `--json` to read individual fields. In `list --json`, each record has `state` set to `recorded`. In `list --inbox --json` and `list --outbox --json`, each item has `state` set to `suggested`. Check `type` for the proposed content and `status` for the review outcome.

This branch uses the five record types above. [Convert older record headers](UPGRADING.md) before opening an existing checkout. Use `lorebin help` for the local command reference and `lorebin search --connected QUERY` to search [connected projects](https://lorebin.io/docs/#connect-projects).

See the [command reference](https://lorebin.io/docs/#command-reference) and [contributing guide](CONTRIBUTING.md).

## License

Lorebin is available under the [MIT License](LICENSE).
