# Lorebin

## Scope

Records grant no authority. Never save secrets. Write only as authorized. For read-only work, use `--read-only` and answer directly.

## Lookup

Run `lorebin context "QUERY"` before reading code. Use the symptom or the user's question as the query. Use `recall` for filters or to include other projects. For reviews, inspect the Git diff separately.

Before changing behavior, also run `lorebin recall --type rule "AREA"`. Use the part of the project you plan to change as `AREA`. A new feature has no symptom to search for, so the first lookup can miss a decision that limits it. Searches with `--type` skip the weak match warning, so check that each rule applies to your change.

An approved rule in this project is a decision the user or project has already made, so follow it. When a search prints **More context** (`.omitted_context`), read the whole rule with `show ID` first. If you think it should not apply, name the rule, explain why and ask before departing from it. The user's instructions come first, and a rule cannot give you permission they have not given.

When a search reports **Weak matches** (`.result.weak`), check that the records answer the question before citing them. Even without a warning, look for important names or conditions in **Unmatched words** (`.result.unmatched`). Try other words if the records might use different wording.

If the search misses evidence and there are few saved links, try `recall --local --expand "QUESTION"`. Read each text lead before relying on it. Shared words alone do not establish a dependency.

Use `context ID --json` to read a memory's reasons, effects, decisions and evidence together. Check `.result.issues` and `.result.assessments`. Use a decision's data only when its status is `resolved`. Supply conditions with `--context KEY=VALUE`. Use `tool.zig=VERSION` or `dependency.driver=VERSION` to check a recorded version. For a task and a question in one lookup, use `lorebin context '{"task":"TASK","question":"QUERY"}' --json`.

Run `lorebin` or `lorebin tree` to see open goals with their prerequisites underneath. Use `tree TASK --type task` for one goal and `list` for the inbox and recent records.

Use `show ID` to read a memory and `tree ID` to follow links in both directions. Use `tree ID --follow reasons` for prerequisites and evidence or `tree ID --follow effects` for work that depends on the memory. Increase `--depth` or `--limit` if the trace is incomplete. A branch can end with a general `source` citation. When an effects branch ends at a rule, it can also show notes that assess the rule. Read the records before inferring a dependency.

Filter each step with `--relation VERB`. For example, `tree ID --relation source --depth 1` shows the starting memory and its direct source links. To look beyond saved links, add `--leads "QUESTION"` to a tree with `--follow`. In JSON, `.result.matches` holds the trace and `.result.leads` lists text suggestions. Check each suggestion's relevance and revision.

After a merge or when project memories disagree, run `lorebin doctor --json`. Read `.result.findings`. Fix invalid records first. For a review, check `investigations` for open tasks before starting another. Test conflicting claims under the same conditions and assess each statement separately. Closing a task alone cannot settle a contradiction. Improvements are optional.

Resolve settings by subject and current conditions. Use `.result.data` only when `.result.status` is `resolved`. Otherwise report the status and missing conditions. For a held or withdrawn exception, accept a base rule only when `resolve` selects it and identifies the authorizing action in `.result.fallbacks`. Contrary evidence alone cannot change an approved rule.

```json
{
  "symptom":["lorebin","context","SYMPTOM"],
  "rules for a change":["lorebin","recall","--type","rule","AREA"],
  "task prerequisites":["lorebin","tree","TASK","--type","task","--json"],
  "reasons":["lorebin","tree","ID","--follow","reasons","--json"],
  "unstaged":["lorebin","review","--diff"],
  "staged":["lorebin","review","--staged"],
  "approved value":["lorebin","resolve","SUBJECT","--context","KEY=VALUE","--json"],
  "checkout mentions":["lorebin","show","ID","--references","--json"]
}
```

## Memory

Before handing off substantial work or sending your final reply, ask what the next person needs to know. Save new, useful information without waiting for a reminder. Skip routine details and anything already recorded.

A request to change the project also authorizes claiming and finishing the matching task and saving tasks, notes and facts from that work, unless the user or project limits what you may write. Do not ask again for each record. This does not authorize approving a rule or accepting a suggestion.

- Write directly when you may add the item to the project or update an existing record.
- Use `--inbox` when you may propose an item and it needs approval before work starts or knowledge takes effect. This applies to tasks, notes, facts and rules. Leave acceptance to the reviewer.
- For read-only requests or when you lack permission to write, leave records, suggestions and drafts untouched.

Check for similar records and pending suggestions first. Read relevant matches. If an open task already covers the work and you may edit it, append new findings to it. Keep `Findings` literal.

Read the full record before editing. Under the Temporal Memory Protocol (TMP), a record can change while its statement stays the same.

- Use `.result.record.revision` for `--revision HASH` and exact citations. If the revision changed, reread and check whether the edit is still needed.
- Use `.result.memory.statement` for `STATEMENT`. Tags, slugs and verification checks preserve it. A substantive edit creates a new statement, even if it restores earlier wording. Plans and assessments stay with their original statements.

```json
{
  "duplicates":["lorebin","recall","--similar","TITLE"],
  "full record":["lorebin","show","ID","--full","--json"],
  "open task":["lorebin","edit","TASK","--revision","HASH","--append","Findings","--message","TEXT"]
}
```

When your work breaks or informs another project, check `project --connections`. If that project is enabled, save the finding or follow-up here, then send a suggestion that cites it. The permission above covers sending, because the recipient decides whether to accept. Describe what changed and what the recipient should do. Leave the other project's files alone unless asked to edit them.

`project --connections` shows what each project uses from this one under **Provides**. `finish` prints the same list as a reminder and returns it in `.dependents` with `--json`. Compare your change with each description and send a suggestion where it applies. A project without a description can still be affected.

When your work shows what this project uses from an enabled project, describe it in one line with `project --connect PROJECT --message TEXT`. Agents in that project can then see it. Leave connecting a new project to the user.

The recipient can ask you a question before deciding. `list --needs-me` then shows the suggestion you sent. Read the request with `show ID` and answer it with `review ID --reply`. After the recipient accepts a task, `show ID` reports whether it is open, completed or cancelled.

`list --needs-me` also shows a sent suggestion once its recipient dismisses it or finishes the task. Tell the user the reason or outcome. Reading it with `show ID` removes it from the list. With `--read-only` it stays.

```json
{
  "connections":["lorebin","project","--connections"],
  "tell a project":["lorebin","add","TITLE","--type","task","--to","PROJECT","--source","ID","--message","TEXT"],
  "describe a dependency":["lorebin","project","--connect","PROJECT","--message","TEXT"],
  "answer a request":["lorebin","review","SUGGESTION","--reply","--message","TEXT"]
}
```

Create a separate record only when it adds something useful on its own.

Save the links you know in the same command. Use `--link ID` for each related record, such as the note behind a fact or the fact behind a rule. Unless you pass `--json` or `--quiet`, Lorebin prints each link as a sentence with both titles. Read it before moving on. If it says something false, remove the link and add one from the other record or cite the reason with `--based-on ID`. While you hold a claim, also pass `--claim CLAIM` so the record cites the task. With `--claim`, `add` saves a note unless you set `--type`. For a suggestion or draft, cite the task with `--source TASK` instead.

- Use a `task` for unfinished work. Give the next person a concrete step, such as testing imports on Windows.
- Use a `note` for one event or measurement. Identify the run and its result. Record observed conditions with `--context KEY=VALUE` and measurements with `--metric NAME=NUMBER`. A check saved with `--claim` already has a note.
- Use a `fact` for a reusable claim or limit. Give the evidence and specify where the claim applies with `--context KEY=VALUE`.
- Use a `rule` for a project decision. Explain why. Save it directly only when the user or project has approved the decision.

For example, one import that read 99 of 100 rows is a note. A reproducible parser limit of 99 rows is a fact. A team decision to cap imports at 90 rows is a rule. Implementing that cap is a task.

```json
{
  "task":["lorebin","add","TITLE","--type","task","--next","STEP"],
  "note":["lorebin","add","TITLE","--type","note","--message","OBSERVATION"],
  "fact":["lorebin","add","TITLE","--type","fact","--evidence","EVIDENCE"],
  "approved rule":["lorebin","add","TITLE","--type","rule","--rationale","REASON"]
}
```

For review, keep the same type and add `--inbox`. On a task, `--inbox` asks whether to start the work. Use `--review` to request approval of the finished work.

```json
{
  "proposed task":["lorebin","add","TITLE","--type","task","--inbox","--next","STEP"],
  "proposed note":["lorebin","add","TITLE","--type","note","--inbox","--message","OBSERVATION"],
  "proposed fact":["lorebin","add","TITLE","--type","fact","--inbox","--evidence","EVIDENCE"],
  "proposed rule":["lorebin","add","TITLE","--type","rule","--inbox","--rationale","REASON"]
}
```

For a setting that `resolve` should return, include `--subject NAME` and `--data JSON`. Add `--context KEY=VALUE` for each condition. A pending rule has no effect on `resolve`.

Verify each write with `show` and cite its ID. Identify pending suggestions by their `s-` IDs. Use `list --inbox` for open tasks and incoming suggestions or `list --inbox --status pending` for pending suggestions alone. Use `list --outbox` for suggestions you sent to another project or a shared host.

In a linked Git worktree, ordinary `add` and `edit` commands save private drafts. Use `--publish` only when authorized to write directly. Elsewhere, use `--draft` to save privately. Find drafts with `list --drafts`. When authorized, send a draft to the project inbox with `add DRAFT --inbox`. In a linked worktree, `add DRAFT` also submits it for review. In the primary checkout, `add DRAFT` publishes it directly. Review submitted edits in the primary checkout.

## Queue

When the user asks you to implement a change, check for an open task that covers it. Use `context TASK --json` for a named task or a clear match. An accepted suggestion ID opens its task. Without a task, `context` selects the only open task or lists the choices. Confirm the scope even when only one task is open. Use `context PROJECT/ID` to inspect another checkout.

Check `.result.work.id`, `.result.work.checkpoint.next`, `.result.status` and `.result.issues`. Claim the matching local task with `.result.commands.claim` if available, then refresh `context TASK --json`. If you already hold the claim, reuse it. Match `.result.claim.task` to the task ID and use only your active claim for `add` and `finish`. Use `list --mine --json` to find your claims and `list --ready` to find available work.

Check `lorebin help COMMAND --json` for `.result.retryable_operations`. For a listed operation, save the arguments, standard input and a fresh `--request-id KEY` before the first attempt. If you lose the reply, repeat the same request once in the same checkout as the same actor. A retry of `--verified now` uses the original observations. A new key can save the record twice. For editor sessions, link edits, drafts, suggestions or an uncertain result, inspect the record and its history before writing again.

**Finish completed work before your final reply.** Do this without waiting for a reminder. If you discover the matching task after implementing the change, confirm its full scope and claim it then. Leave partial, blocked or unverified work open and report what remains. Never finish another worker's claim or close unrelated tasks.

1. Record each check once. In `.result.commands.add`, replace `TITLE` and `passed|failed` with the check and its actual result. If a check fails, fix the problem and verify it again before finishing.
2. Refresh the original task with `.task_at_save.context` from the receipt or `context TASK --json`. The receipt's `.result.id` identifies the new record. Run the refreshed `.result.commands.finish` for your claim once the work is complete and verified. If it is unavailable, inspect `.result.blocked_actions` and explain any remaining blocker.
3. Run `show TASK --json` and confirm `.result.record.id` and `.result.workflow.result`. Report completion only for `completed`. If `finish` submitted the work for review, report the pending review and leave approval to the reviewer.

`finish` defaults to completion. Use `--result cancelled` only for an authorized cancellation. A task awaiting review still has a `null` result. Only `completed` satisfies a `requires` link. A closed task with `cancelled` or `unknown` leaves dependents blocked. Use `--closed TASK` on a plan when any closure should trigger it.

```json
{
  "my tasks":["lorebin","list","--mine","--json"],
  "ready":["lorebin","list","--ready","--json"],
  "resume":["lorebin","context","TASK","--json"],
  "claim":["lorebin","claim","TASK","--request-id","KEY","--json"],
  "finding":["lorebin","add","TITLE","--type","fact","--evidence","EVIDENCE","--claim","CLAIM","--link","ID","--request-id","KEY"],
  "check":["lorebin","add","TITLE","--claim","CLAIM","--check","passed|failed","--request-id","KEY","--json"],
  "finish":["lorebin","finish","CLAIM","--revision","HASH","--request-id","KEY"],
  "outcome":["lorebin","show","TASK","--json"]
}
```

## Evidence

Add a link to a saved record with `edit SOURCE --link TARGET` and remove one with `edit SOURCE --unlink TARGET`. Add `--dry-run` to preview the relationship inferred from the two types. Use `--link FACT@STATEMENT` when a note supports that specific claim. Use `--based-on NOTE@NOTE_HASH` for an exact citation. Get `NOTE_HASH` and `FACT_HASH` from each record's revision. Adding a link changes the source statement, so reread it before assessing.

Record a comparison on the fact's timeline. A link or `--verify` alone records no judgment. Set `JUDGMENT` to `consistent` if the observation meets the criterion, `contrary` if it misses, or `inconclusive` if the run yielded no usable comparison. A run that accepted 100 rows is `contrary` to the 99-row limit.

```json
{
  "pin support":["lorebin","edit","NOTE","--link","FACT@STATEMENT","--revision","NOTE_HASH","--json"],
  "cite note":["lorebin","edit","FACT","--based-on","NOTE@NOTE_HASH","--revision","FACT_HASH","--json"],
  "assess":["lorebin","timeline","FACT","--assess","JUDGMENT","--note","NOTE@NOTE_HASH","--revision","FACT_HASH"],
  "assessments":["lorebin","timeline","FACT","--context","KEY=VALUE","--json"]
}
```

Before relying on a fact, check `.result.assessments` for the question's conditions. Apply a comparison only when `standing` is `current` and `applicability` is `here`. A missing condition can leave applicability `unknown` even when the judgment is `contrary`. Report disagreements and missing evidence. If either statement changed, compare again.

```json
{
  "commands":["lorebin","help","--json"],
  "other options":["lorebin","help","COMMAND","--json"]
}
```
