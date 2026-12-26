# Workflow for Lorebin 0.21.0

- TYPE: note
- CREATED: 2026-12-25T23:06:29.893Z
- UPDATED: 2026-12-25T23:06:29.893Z
- SLUG: v021-workflow
- TAGS: v0.21.0, roadmap
- ACTION: {"id":"2rf3qypca95x","action":"create","statement":"54d74bf6ff50f6f9e69dfa1a93d5fb847d918ed9c65c4e2bfafb619f71e4a85d","created":{"at":"2026-12-25T23:06:29.893Z","actor":"akc"},"data":{}}

Lorebin 0.21.0 should help people find the evidence behind a decision and help agents finish interrupted work. This plan adapts the example in `s-1n38gykegqgn` to the v3 CLI. The owner decides when to start workers and which submissions to approve. Lorebin tracks each task under one ID through both reviews.

## Plan

| Task | Work | Prerequisites |
| --- | --- | --- |
| `v021-cases` | Add fresh trace and project questions. | None |
| `v021-warnings` | Detect unanswered questions on familiar topics. | None |
| `v021-handoff` | Test recovery after an interrupted claim and improve the handoff. | None |
| `v021-leads` | Look for missing evidence beyond saved links. | `v021-cases` |
| `v021-project` | Find evidence in real project history. | `v021-cases` |
| `v021-compare` | Evaluate the combined search changes on reserved questions. | `v021-leads`, `v021-project`, `v021-warnings` |
| `v021-candidate` | Document and verify the release candidate locally. | `v021-compare`, `v021-handoff` |

## Coordinate the work

> Show the owner the ready tasks and wait for permission to start workers. Give each worker a separate Git worktree. Before starting a dependent task, check that its branch includes the reviewed prerequisite commits. Lorebin tracks completion. Git carries the code.

```sh
lorebin list --type task --tag v0.21.0
lorebin list --ready --tag v0.21.0
lorebin list --blocked --tag v0.21.0
```

Use one queue. For enforced separation, the owner can run `lorebin serve --listen unix` from the main checkout and issue separate credentials for implementation and review with `lorebin policy --grant NAME --role worker`. If the orchestrator will record the owner's decisions, grant it the `editor` role with `lorebin policy --grant orchestrator --role editor`. Set only that actor's `LOREBIN_TOKEN` in each worktree and run `lorebin project --join unix:SOCKET` with the absolute path to the host's `.lorebin/state/serve.sock`. Keep credentials private. Leave mirrored records out of worker commits.

For a trusted local team, use a distinct `LOREBIN_AGENT` per actor and pass the same `--root DIR` to every Lorebin queue command. Local names alone do not restrict access.

## Implement one task

> Claim one ready task. Stop on an empty poll. Read the full task and handoff, follow the next step and run the named checks. Report the branch, base commit, submitted commit, commands and results. Submit passing work for review.

Build with `zig build` and use the repository's `zig-out/bin/lorebin`. For comparisons, build commit `6049d4220e8ca89ac0630edda14c1299751247ab` in a separate checkout. Set `BASELINE` to that 0.20.2 binary's absolute path. Use the same build options for the candidate.

Replace uppercase placeholders with actual values. Use a fresh request ID for each write. If a reply is lost, retry the identical command with the same actor and key.

```sh
lorebin claim --tag v0.21.0 --request-id POLL_KEY --json
```

Stop if `.result.empty` is true. Otherwise take `TASK` from `.result.claim.task` and `CLAIM` from `.result.claim.id`. Renew long claims before the 15-minute lease expires. Use the current `.result.record.revision` from the handoff for each write. Refresh it after the report.

```sh
lorebin show TASK --full
lorebin show TASK --handoff --json
lorebin report CLAIM --check passed --revision REVISION --message "RESULTS" --request-id CHECK_KEY
lorebin show TASK --handoff --json
lorebin finish CLAIM --revision CURRENT_REVISION --commit COMMIT --message "SUMMARY" --request-id SUBMIT_KEY
```

If a check fails and the worker cannot fix it, report the failure and release the claim using the failure commands below.

## Review with the owner

```sh
lorebin list --needs-me --tag v0.21.0
lorebin show TASK --full --json
lorebin show TASK --history
git diff BASE...COMMIT
```

Inspect the check report and commit in `.result.workflow.state.submitted`. Show the owner the diff, results and task revision. Wait for a decision. For requested changes, run `lorebin review TASK --request --revision REVISION --message "REASON" --request-id CHANGE_KEY`. For explicit approval, run `lorebin accept TASK --revision REVISION --request-id APPROVAL_KEY`. If the revision changed, show the new submission for a fresh decision.

## Check the approved commit independently

> A different worker claims the approved task with `lorebin claim TASK --request-id REVIEW_KEY --json`. Check out `.result.workflow.state.review.submission.commit` in a separate worktree. Test the failure case and rerun the named checks. Use the new `.result.claim.id` as `CLAIM`.

On success, report the passing check and finish with the refreshed revision and the same approved commit. Confirm that `.result.workflow.result` is `completed` in `lorebin show TASK --json`. Only then can dependent work start.

On failure, record the defect and release the claim. A failed independent review returns the same task to implementation. The replacement needs new checks and approvals.

```sh
lorebin report CLAIM --check failed --message "DEFECT" --request-id FAILURE_KEY
lorebin claim CLAIM --release --reason "WHAT_TO_FIX" --request-id RELEASE_KEY
```

Use `lorebin list --records --type task --tag v0.21.0` for closed tasks and check each result. The workflow ends with the local candidate report. Tagging, pushing and publishing are outside this plan.
