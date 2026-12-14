# Use the shared inbox to reconcile work across branches and worktrees

- TYPE: note
- SOURCE: 20261212-xxxptmgmjz
- SUGGESTION: 20261214-tjh3w8daqs
- TAGS: agents, workflow
- FILES: src/Suggestion.zig, src/index.zig

## Proposal

Check for related work before submitting a suggestion or creating a record. Within a project, reuse an existing ID when the work is the same. If the issue affects this project and the only match is in another project, create a local suggestion and cite the external record. Each project owns its own investigation, fix, verification and status.

Use the project ID to decide which rule applies. Worktrees and clones with the same project ID share one inbox on this machine. A fork with a new project ID owns its own inbox, even if it inherited the same record IDs. People and agents decide whether two reports describe the same problem. A match alone never blocks a submission or changes a record.

## What Lorebin 0.4.6 does today

`lorebin similar TITLE --file PATH` and `lorebin show ID --similar` compare titles and files against records in the current checkout and actionable suggestions in the shared inbox. `lorebin list --inbox --all` includes past outcomes. Even `lorebin search --global` selects one checkout per project.

In a test with two linked worktrees, B found A's pending report about duplicate cache writes. After A accepted it, B could still read the outcome by suggestion ID, but the task existed only in A. Both `similar` and `search --global` missed it from B. Running `lorebin --root ../a similar "Duplicate cache writes"` found the task. An identical submission returned the accepted outcome, but a reworded report created another suggestion.

An earlier test with 0.4.5 showed why status matters. Closing a task in one checkout left it open in the others. Accepting two differently worded reports in different checkouts created two tasks for the same problem. Both checkouts passed `doctor`.

## Step 1. Find related records across checkouts and projects

Use `lorebin similar TITLE` before creating work and `lorebin show ID --similar` during review. Extend both read-only commands to check the records below, including open tasks, closed tasks, notes and decisions. When the current project is in scope, check its shared inbox once for pending suggestions and acceptances in progress. Keep other projects' inboxes private.

| Proposed scope | Records to check |
|---|---|
| `--local` | Only the current checkout. |
| `--worktrees` | The current checkout and every available registered checkout with the same project ID. |
| `--connected` | The worktrees above and one selected checkout per enabled direct connection. |
| `--project ID` | Only named projects. Repeat the flag to select more than one. |
| `--global` | All current-project worktrees and one selected checkout per other registered project. |

By default, check the current project's registered worktrees and its enabled direct connections. If `lorebin project scope` is `local`, omit the connections. For other projects, use the preferred or only available checkout. Flag incomplete results in text and JSON when a checkout is unavailable or the choice is ambiguous. Ordinary `search` keeps its existing scope.

Show why each result matched, where it came from and its status. Group copies by project ID and record ID. Show identical revisions once with their locations. If revisions differ within the selected scope, show each revision with its status, checkout and branch when known, even if only one version matched. If A shows a task as closed and B shows it as open, compare the fix with B's commit before deciding what to do. Neither state overrides the other.

### How to act on a match

| Match | Recommended action |
|---|---|
| Same pending suggestion | Reuse its ID and skip submission. Add new evidence once review history is available. |
| Acceptance in progress | Retry the same suggestion in the checkout that reserved the record ID. |
| Same open task in this project | Reuse the task ID and inspect the checkout that contains it. |
| Closed task in this project | Check whether the branch contains the fix. Cite the resolution or track a confirmed regression separately. |
| Local note or decision | Reuse the finding or cite the decision. Put contrary evidence in a linked proposal for maintainer review. |
| Record in another project | Even if the external task is closed, keep the local issue. Cite the external task, note or decision and verify any fix locally. |
| Similar wording or the same file, different problem | Allow a separate suggestion. |

If the issue affects this project, create a local suggestion unless a local match already covers it. In that case, keep the local ID and add the external reference during review.

### Example across projects

Suppose zenv fixed a SQLite locking problem and Lorebin shows similar symptoms. If Lorebin has no matching local issue, submit a suggestion to Lorebin's own inbox. Today, `new --inbox` accepts one local source. Extend it to accept one local or qualified source. In this proposed example, replace `PROJECT/ID` with zenv's full project and record IDs.

```sh
lorebin new "Investigate SQLite locking in Lorebin" --inbox --source PROJECT/ID -m "Reproduce with two writers and check whether the zenv fix applies."
```

Preserve the qualified `SOURCE` on acceptance. This citation sends nothing to zenv. To send a suggestion to another project, use `lorebin new TITLE --outbox PROJECT --source ID -m TEXT` with a local source and an enabled connection. The recipient controls acceptance and records the sender's contribution as `ORIGIN`.

## Step 2. Keep review history in the shared inbox

Keep each submission immutable. Store its events in the machine-local registry so rebuilding a checkout's search index preserves them. For example, B can add a failing test to A's pending report without submitting a duplicate. The following commands are proposed.

```sh
lorebin review ID --request-changes -m "Which commit did you test?"
lorebin review ID -m "Reproduced at commit abc1234 with two writers."
lorebin show ID --history
lorebin show ID --history --json
```

Show events oldest first, using a sequence number to break timestamp ties. Record submission, requests for changes, evidence, acceptance, dismissal and withdrawal. Include UTC time, acting project, optional self-reported reviewer, reason or evidence and any resulting record ID. Capture branch, commit and observed record revision when available. Show only known facts for older suggestions.

Requests and replies keep the suggestion pending. Preserve the receiving checkout's acceptance policy. Keep internal reviews private and show the sender only the outcome and feedback intended for it through `list --outbox` and `show ID`. A review grants no permission to change a record.

## Step 3. Reconcile duplicates explicitly when needed

Refresh matches before acceptance. A reviewer can group duplicate suggestions while retaining each original and its history. To merge evidence into an existing local task or note, propose `lorebin accept ID --into RECORD --revision HASH`. Use the current checkout or an explicit `--root DIR`. Defer a dedicated review checkout until a workflow needs one.

Check the target project, checkout, branch and revision before writing. If the target changed, leave the suggestion pending. Preserve the record ID, status and prior text. Record the target in the history and make interrupted retries safe against duplicate appends. Never merge into a different project or change an approved decision through this command.

## Scope and verification

Test the A and B scenario before and after acceptance, conflicting open and closed revisions, unrelated bugs in one file, an unavailable checkout and a local issue with a closed external match. Verify that concurrent replies survive, identical retries add no duplicate events, and private entries stay out of the sender's view. Test a branch switch and a task closed during review. Retry interrupted acceptance and merging to confirm each produces one outcome and writes the evidence only once.

Discovery cannot reserve work. Two agents can check simultaneously and both find nothing. Coordinate assignments by full task ID and verify the fix on the target branch before closing. Keep `task`, `note` and `decision` as the record types. Defer `TYPE: review`, scanning inactive Git branches and coordination across machines.

This replaces inbox suggestion `20261214-qj8batac2x`. Related records cover checkout selection (`20261212-xxxptmgmjz`), review policy (`20261213-06fe3ryxsd` and `20261213-mfct0b5fa1`), acceptance recovery (`20261213-04fsnaav81`), agent coordination (`20261213-t7dbj5qsa9`) and the current CLI (`20261214-qarn5wwnr9`).
