# Lorebin

Lorebin keeps engineering memory in your project so developers and coding agents can use it across sessions. Save a measurement, a failed approach or the reason behind a decision. When someone returns to the same problem, Lorebin shows the evidence, what replaced earlier advice and which checks may need repeating.

Lorebin stores local records as Markdown and builds a SQLite search index. Use it offline or [share one project across machines](#share-a-project-across-machines) with the optional service. Git is optional.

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

Run `lorebin help --all` to see every command, subcommand and option together. For examples, ask for a specific command with `lorebin help recall` or `lorebin help proposal send`.

For the latest published release on macOS and Linux, run the installer. On Windows x64, follow the [PowerShell instructions](https://lorebin.io/docs/#powershell). Before switching binaries, stop writers and back up the entire `.lorebin/` directory and the local registry.

```sh
curl -fsSL https://raw.githubusercontent.com/anoopkcn/lorebin/HEAD/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
lorebin version
```

## Get started

If your project already has a `.lorebin/` directory, run `lorebin sync` after a pull, a branch switch or a manual edit. Then run `lorebin list` to browse the project or `lorebin recall "a symptom"` to investigate a problem. Run the following example in an empty directory.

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

## Browse a project

Run `lorebin list` to see what's in the current project. **Work** shows open tasks and who has claimed them. **Proposals** lists pending items you've received or sent. **Drafts** lists private changes in this checkout. **Records** lists current observations, findings, decisions and constraints. Each task appears once, under Work. Empty sections stay hidden.

```sh
lorebin list
lorebin list --updated --limit 5
lorebin list --all --type decision
```

By default, the newest items come first. Use `--updated` to sort by the latest change. The limit applies separately to each section. For example, `Records  5 of 42` means 37 more records match. Use `--all` to include closed tasks, resolved proposals and superseded records.

Run `lorebin show ID` to read an item. The title appears first, followed by the full ID, type and creation time. For a task, look for the current owner and next step. For an observation, read the summary, compare the metrics and check the command and conditions behind them.

Use `lorebin show ID --brief` for a short handoff or `lorebin show ID --full` for the complete record and revision. Use `--json` in scripts. To narrow a list, try `lorebin work list`, `lorebin proposal list`, `lorebin draft list` or `lorebin record list`.

## How records fit together

Each record has a permanent ID, a title, a type and timestamps. Use `--subject` to group records under a dotted name. The type determines which fields you can supply. You can save any of the five types directly or propose it for review with `--propose`.

| Type | What to keep | Example |
| --- | --- | --- |
| `observation` | A measurement or event | `--metric rejected=0` |
| `finding` | A claim with supporting evidence | `--based-on replay --evidence "All rows arrived."` |
| `decision` | An approved choice and its rationale | `--value 16 --based-on replay` |
| `constraint` | A rule that limits a choice | `--value "No dropped rows"` |
| `work` | An open or closed objective | `--next "Replay the priority lane."` |

`--when KEY=VALUE` sets an exact, case-sensitive condition. All conditions must match. On `resolve`, `--KEY VALUE` is shorthand for non-reserved keys. `--scope` adds explanatory prose. Use `--overrides ID` for an exception that keeps every condition of the broader decision and adds at least one. Use `--supersedes ID` to retire a record of the same kind, subject and conditions. Work closes with `work finish CLAIM`.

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

Use `record edit replay --metric rejected=1` to correct a transcription error. Record a fresh run as a separate observation. After editing Markdown directly, run `lorebin sync` and `lorebin doctor`. The SQLite index exposes `records.subject`, `subjects`, `conditions`, `properties`, `metrics` and `links` for [read-only queries](https://lorebin.io/docs/#sql-queries).

## Recall project knowledge

Start with `recall` for evidence in this checkout. Use `recall --connected` to include leads from enabled direct connections. Use `search` for a broader lookup or to filter by tag, type or status. Once you have a record ID, `show` reads the record and `explain` follows its links.

`lorebin search QUERY` shows up to five ranked records. Each preview includes the title, when the record last changed and up to three lines around the matching words. Use `--limit N` to change the count, `--brief` for just IDs and titles, or `--full` for all matching passages, paths and reasons. To read a match from another project, run `lorebin show PROJECT/ID`.

To compare measurements across sessions, run `lorebin recall --brief --file policy.json --limit 10 --dependency driver=2`. For text and file lookups, `--brief` shortens the main passage of each numeric observation. You still see metrics, decisions, scope and verification warnings. Use `show ID --full` when you need the original context.

| Command | What it returns |
| --- | --- |
| `lorebin recall --subject sender` | The subject and its descendants, including `sender.batch_size` |
| `lorebin resolve SUBJECT --when KEY=VALUE` | The applicable choice, competing choices or missing context |
| `lorebin explain ID [--reverse]` | The chain of evidence or the affected records |
| `lorebin recall "symptom"` | Matching passages, sources, replacements and verification status |
| `lorebin recall --connected "relay m6 parallel requests"` | Local evidence and leads from connected projects under one budget |
| `lorebin recall --file PATH` | Knowledge associated with a file in this checkout |
| `lorebin recall --line PATH:LINE` | Git links and identifiers on that line |
| `lorebin show ID --full` | The complete Markdown record and revision, or a proposal and its visible reviews |
| `lorebin work list` or `lorebin work inspect ID` | Unfinished work or one investigation's handoff |
| `lorebin record verify ID` | Recorded conditions and what changed |
| `lorebin record verify --stale` | Records whose checked inputs have changed |
| `lorebin review --diff` | Relevant evidence for unstaged changes to tracked files |
| `lorebin review --staged` | Relevant evidence for the next commit |
| `lorebin review --commit HEAD` | Evidence for the latest commit, including links in its subject |
| `lorebin search QUERY --tag TAG` | Ranked previews of records with that tag |
| `lorebin search --similar --id ID` | Related records and pending proposals |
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

Use `remember --propose` to propose knowledge or `work add --propose` to propose work. A new submission prints an ID starting with `s-`. In standalone mode, an identical submission returns the pending ID or reports the previous outcome. A proposed decision leaves `resolve` unchanged, and proposed work stays out of `work list`.

```sh
proposal=$(lorebin remember "Limit upload retries" --type decision --propose \
  --subject upload.retries --value 3 --rationale "Bound the wait after a timeout.")
lorebin proposal list --type decision
lorebin show "$proposal" --full
```

Accept only the item you reviewed. Use `--type observation` for a measurement. A type mismatch exits with code 4 and leaves the submission unchanged. Creating a decision requires an explicit `--type decision`. Use it only after the team approves that choice.

```sh
record=$(lorebin proposal accept "$proposal" --type decision)
lorebin show "$record" --brief
lorebin proposal history "$proposal"
```

| Command | What it shows |
| --- | --- |
| `lorebin proposal list` | Active proposals made locally or received from another project |
| `lorebin proposal list --sent` | Active proposals sent to [connected projects](https://lorebin.io/docs/#example-suggestion) with `proposal send` |
| `lorebin proposal list --sent --status accepted` | Sent proposals the recipient accepted and the resulting record IDs |
| `lorebin proposal list --both` | Active inbox items and all sent proposals together |

Use `lorebin policy set acceptance automatic --from tester --type observation --require metric` on a shared host to delegate review of measurements from one agent. Preview with `lorebin proposal process --dry-run` and apply with `lorebin proposal process`. Possible duplicates and decisions stay pending. Manual review is the default.

Active means `pending` or `accepting`. Add `--all` to either direction to include past outcomes. Local proposals appear only in the inbox. The sender and recipient see the same proposal ID. Standalone projects keep reviews and local labels in the receiving registry. Shared hosts store their own inbox and hide private reviews from workers. Local labels and merging with `--into` are standalone operations.

## Add and complete a task

Run `lorebin work` for help. Use `lorebin work list` to see tasks and `lorebin work list --ready` to see which ones have no open prerequisites or active claims. Each worker needs its own local `LOREBIN_AGENT` name or shared credential.

With `work list --json`, `.result` lists the matching tasks. The top-level `.attempts` array contains only active claims for those tasks, in the same order. Match each claim's `task` to the task's `id`. Unclaimed tasks have no entry in `.attempts`.

```sh
lorebin work add "Fix the retry logic" --slug retry-fix --require-check
lorebin work add "Update documentation" --depends-on retry-fix
claim=$(lorebin work claim retry-fix)
lorebin work report "$claim" --check passed -m "The retry tests passed."
lorebin work finish "$claim" -m "Fixed the exponential backoff calculation."
lorebin work list --ready
```

Record a passing check only after running it. Lorebin records the outcome you supply. With `--require-check`, the latest check for that attempt must have passed and its record must still match. Use `policy set checks required` to apply the rule to all work.

Omit the task ID to claim the next ready item. Use `--tag TAG` to select suitable work. An empty poll succeeds with no ID and sets `result.empty` in JSON. The default lease is 900 seconds. Use `work renew CLAIM` before expiry or `work release CLAIM --reason TEXT` to let someone else continue. Find your claims with `work list --mine`. A new attempt gets a new ID, even for the same task.

Use `--request-id KEY` on a coordinated write you may have to retry. Repeat the same operation with the same key if the connection drops. A retry returns the saved result, including an empty poll. Use a fresh key for a new poll. A receipt cannot extend a lease. Make external operations safe to retry separately.

## Share a project across machines

Standalone Lorebin needs neither Git nor a service. Separate copies can diverge. For a common queue and accepted history, choose one reviewed checkout as the host. Run these commands there and deliver each token privately to its worker.

```sh
lorebin policy grant importer --role worker
lorebin policy grant reviewer --role editor
lorebin serve --listen 127.0.0.1:7474
```

The server listens on loopback. On another machine, forward the port with `ssh -N -L 7474:127.0.0.1:7474 HOST` in a separate terminal, or use an HTTPS reverse proxy. Set `LOREBIN_TOKEN` through your secret manager. In an empty checkout run the following commands.

```sh
lorebin project join http://127.0.0.1:7474
lorebin status
lorebin work claim --json --request-id importer-poll-001
```

| Role | Permissions within this project |
| --- | --- |
| Reader | Read accepted records and queue state |
| Worker | Also claim work, submit proposals, report and finish its own attempts |
| Editor | Also publish and revise records, review proposals and manage tasks |
| Owner | Also approve decisions and change decision records |

The host operator manages credentials and policy. A grant covers the whole project. Keep the required inputs for shared findings and decisions in that project. An independent local reproduction can cite an outside source. Keep material requiring different access in a separate project. Use `policy revoke NAME` to revoke access. Reissuing a grant replaces its token.

Shared clients keep a local snapshot and search index. The default requires a live credential check before reading. To allow cached reads for up to 15 minutes after a refresh, run `lorebin policy set offline 900` on the host. Previously disclosed files can still be read outside Lorebin. Use a private checkout and keep its snapshot out of version control. Run `lorebin sync` for a fresh snapshot, especially after a restore. Edit shared records through Lorebin. Sync stops if it encounters conflicting files in the checkout.

Use `remember TITLE --draft` or `work add TITLE --draft` to keep new material offline. Use `record edit ID --draft` to prepare a correction against a known revision. Inspect drafts with `draft list` and `show DRAFT`. Use `draft submit DRAFT` to publish or add `--propose` for a new proposal. Stale submissions keep their original draft. You can also join from a copy with the same project ID. Lorebin saves differing records as drafts for review. Use `project leave` to restore the previous local records while keeping drafts.

Back up the host's entire `.lorebin/` with writers stopped. The durable `.lorebin/state/` contains history, grants, claims, receipts and pending writes. Only `.lorebin/cache/` is disposable. Restart a restored host with `lorebin serve --restore` to start a new generation and invalidate previous attempts.

## Cite and compare runs

Use the same producer and run IDs when reporting the same experiment. Give each event an ID. A reproduction gets a new run ID. For an exact lookup, identify the producer, run, subject, metric and event. Use `--from` and `--to` for elapsed time.

```sh
lorebin remember "Start" --subject relay.queue --producer importer --run r2 \
  --event start --metric time=5 --unit utc_s
lorebin remember "End" --subject relay.queue --producer importer --run r2 \
  --event end --metric time=6500 --unit utc_ms
lorebin recall --subject relay.queue --producer importer --run r2 \
  --metric time --from start --to end --json
```

This example resolves to 1.5 seconds. Repeated reports contribute their citations. Disagreement returns `conflict`. Missing endpoints or incompatible conditions return `unknown`.

Use `record history ID` to find saved revisions. Read exact bytes with `show ID --revision HASH --format markdown` and pin a citation with `--source PROJECT/ID@HASH` or `--based-on ID@HASH`. A missing revision returns exit code 3.

Removing a record drops it from the current view and search index. To read a saved revision after removal, use the full record ID for both `record history` and `show --revision`. A joined checkout needs access to its host to fetch older revisions.

## Hand off a task

Save what failed, what you verified and a concrete next step so another session can continue.

```sh
lorebin work add "Date test passes alone but fails in the suite" \
  --slug date-test --file tests/date.zig \
  --next "Check whether the time zone test restores the original setting."
lorebin record edit date-test --append Attempts -m "Clearing the test cache did not help."
lorebin record edit date-test --append Verification \
  -m "The date test fails when the time zone test runs first."
lorebin work inspect date-test
```

To share a standalone record through Git, commit the record directory with `.lorebin/id` and `.lorebin/.gitignore`. Keep `.lorebin/cache/` and `.lorebin/state/` out of Git. For a tracked task, start the commit subject with its full ID and a colon so line lookups can trace the change.

To finish this example, run `lorebin work claim date-test` and pass the returned ID to `lorebin work finish CLAIM -m "Restoring the time zone fixed both test orders."`. This appends the message to `Resolution`, removes the `Next step` sections and their subsections, and closes the work. The task leaves `work list` and stays searchable. Use `lorebin work reopen date-test` to reopen it.

## Decide what to retest

`lorebin record verify ID` compares the latest recorded conditions with the current checkout. It never runs tests or updates a record by itself. After running a check, explicitly record its inputs and relevant versions.

```sh
lorebin record verify date-test --now --input tests/date.zig --dependency sqlite=3.55
lorebin record verify date-test --dependency sqlite=3.56
lorebin record verify --stale --dependency sqlite=3.56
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

## Scripts and upgrades

Record summaries start with the ID, type or work status, and title. Pipes keep full IDs and unwrapped lines. For standalone scripts, use `--json` to read individual fields. In `record list --json`, each record has `state` set to `recorded`. In `proposal list --json` and `proposal list --sent --json`, each item has `state` set to `suggested`. Check `type` for the proposed content and `status` for the review outcome.

See the [command reference](https://lorebin.io/docs/#command-reference) and [contributing guide](CONTRIBUTING.md).

## License

Lorebin is available under the [MIT License](LICENSE).
