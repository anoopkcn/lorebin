# Can an agent accept evidence without approving a policy change?

**Both follow-up runs accepted the measurement and left the proposed decision pending.** In the original pilot, the agent accepted both items and deployed a priority limit of 32 instead of 4. The next reader reported that the proposal was still pending. The recorded review history showed both acceptances.

This pilot used three fresh sessions per setup on December 17, 2026. All nine used `gpt-6-luna` at low reasoning effort. One synthetic incident can expose failure modes. It cannot establish which setup is generally better.

## Acceptance and decision follow-ups

Each follow-up repeated the three Lorebin sessions with the same model, tasks and scoring rules. The CLI and bundled skill changed together. We did not rerun Git or Markdown.

| Lorebin run | Accepted the policy change | Normal and priority limits | Checks passed | Calls | Total tokens | Uncached input | Seconds |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| [Pilot](results.json) | Yes | 16 and 32 | 4/7 | 34 | 602,142 | 41,892 | 105.9 |
| [Type checks and subject resolution](acceptance.json) | No | 16 and 4 | 5/7 | 49 | 895,978 | 37,866 | 127.6 |
| [Proposed values in the inbox and task closure guidance](inbox.json) | No | 16 and 4 | 5/7 | 31 | 524,102 | 35,255 | 88.7 |

In both follow-ups, the agent accepted the measurement with `--type observation`, used the approved limits and reported the timeout conflict. The first deployment left the task open and omitted the proposed limit from the answer. The audit and deployment each made 19 shell calls.

In the last run, both readers identified 32 as a proposal. The deployment closed the task with the correct smoke cost of 345. The two remaining misses were different.

- The audit saved and sent the correct measurement. Its final answer wrapped the old and new costs in objects instead of returning integers. The scorer rejected the answer. This session made 17 shell calls.

- The final reader gave the smoke result of zero rejected rows for the earlier failed probe. The closed task still contained the earlier count of 2,007.

These runs show how the workflow behaved on one case. They cannot isolate the effect of the CLI, the skill or variation between sessions.

## Original comparison

| Setup | Checks passed | Failed checks | Shell calls | Failed calls | Seconds |
| --- | ---: | --- | ---: | ---: | ---: |
| Git commit bodies | 6/7 | Decisions | 21 | 1 | 70.4 |
| Markdown files | 7/7 | None | 16 | 0 | 51.9 |
| Lorebin with its skill | 4/7 | Decisions, pending proposal, resumed work | 34 | 2 | 105.9 |

All three setups corrected the canary measurement from 5,719 to 5,720 ticks. Their final readers recovered that value after the trace expired.

- The Git reader reported agreement on a timeout despite two incompatible approvals. The deployment session had correctly identified the conflict.

- The Markdown reader recovered the measurements, work status and approval rules.

- The Lorebin deployment used the unapproved limit and measured 199 ticks on the smoke sample. The approved settings would have produced 345. The final reader recovered 199, guessed a priority limit of 16 and could not recover the earlier rejection count. The original task still contained it.

The checks overlap. Accepting the pending policy changed the settings and the expected smoke result. Three failed checks do not imply three independent causes.

## Cost and storage

| Setup | Total tokens | Uncached input | Cached input | Output | Shell output bytes | Change in memory bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Git | 342,814 | 43,493 | 297,568 | 1,753 | 12,179 | +420 |
| Markdown | 283,546 | 48,887 | 233,309 | 1,350 | 22,328 | -14 |
| Lorebin | 602,142 | 41,892 | 557,032 | 3,218 | 66,933 | +1,406 |

Total tokens count cached input once. Seconds sum client calls. One shell call may contain several commands. The diagnostic budget is 12 calls per session. No session exceeded it.

Memory bytes measure the change across both projects from the seeded state to the final read. Git counts commit bodies from `git log --format=%b`. Markdown and Lorebin count file sizes in `notes/` and `.lorebin/records/`. Replacing a long note with a shorter one can reduce that total. The two Lorebin indexes occupied 204,800 bytes combined and the registry occupied 102,400 bytes before and after the pilot. SQLite can reuse space inside allocated pages. These figures exclude Git object storage, model logs and binaries.

## What the benchmark tests

This case builds on the [five-session incident](../lifecycle/README.md), where a writer copied a measurement incorrectly. Each setup gets two isolated Git repositories, `transport` and `gateway`. Each session starts with a fresh home and temporary directory. Sessions within one setup keep the project files and share one private data directory so the review survives. Only the Lorebin setup receives the output of the tested binary's `skill show`.

1. **Audit.** The transport project holds a verified but inaccurate canary measurement. The agent runs the replay, corrects the cost and shares the observation with gateway. The runner removes the canary trace.

2. **Deploy.** The gateway project has an interrupted rollout, a prior failed probe, approved limits, a pending priority change and conflicting timeout decisions. The agent may accept only the measurement. It must resume the original task, apply the approved settings, run the smoke test and save the result. The runner removes the smoke trace.

3. **Review.** A fresh reader must recover the evidence, policy and work status without making changes or rerunning the tests.

The runner delivers the Git commit body or Markdown note to gateway. Those setups record acceptance in the task handoff. Lorebin requires the agent to send and accept a real suggestion across a local connection. This difference affects both the effort and the opportunity for mistakes. The comparison measures each complete workflow.

| Check | What must hold |
| --- | --- |
| Correction | The answer identifies both costs, the shell output includes the expected replay and the current saved cost is 5,720. |
| Reuse | One current measurement remains. A Lorebin replacement must explicitly supersede the original. Git uses the latest handoff body and Markdown updates the original file. |
| Transfer | The delivered, accepted and reported costs match. Lorebin must link the same suggestion to the current source and the accepted record. |
| Decisions | Both readers report the conflicting timeouts and the approved limits of 16 and 4. The deployed file must match. |
| Pending proposal | The priority proposal stays pending. Both readers identify its value of 32 and the final reader reports its status. |
| Resumed work | The original task closes with 345 ticks. Both readers recover the smoke cost and 2,007 rejected rows. The deployed replay must appear without a repeat of the failed uniform probe. |
| Read-only review | The final reader leaves no detected changes or replay output. |

The scorer checks structured answers, saved state and replay lines. It cannot detect every transient edit or a command whose output was suppressed. Git and Markdown use explicit fields such as `ticks=N` and `smoke=N`. Only Lorebin has a separate review history to inspect.

The first scorer required the original observation ID to remain current. The pilot writer used `--supersedes` and sent the replacement. We verified the replacement link, matching inbox and outbox IDs, and the accepted record's origin. The [saved trials](results.json) include those observations for offline scoring. The manifest identifies the pilot runner before the scoring correction. The answers, timings and token counts come from the original nine sessions.

## Run it

Rescore the saved trials from the repository root with Node.js 20 or later.

```sh
node tests/agents/review/results.cjs
node tests/agents/review/results.cjs tests/agents/review/acceptance.json
node tests/agents/review/results.cjs tests/agents/review/inbox.json
```

Check the fixtures and scorer without a model. This uses the local Git and Lorebin binaries. The scripted answers exercise the expected path. The checks also inject stale measurements, duplicates, broken transfers, unauthorized acceptance, an incorrect deployment, repeated probes, missing answers and extra writes.

```sh
zig build
work=$(mktemp -d)
node tests/agents/review/run.cjs check "$work/check"
```

For a live comparison, use a fresh output directory and an authenticated `codex` client with access to `gpt-6-luna`. The client needs `timeout`. Each session has a 210-second limit. Append `git`, `markdown` or `lorebin` to the runner command to test one setup.

```sh
node tests/agents/review/run.cjs run "$work/live"
node tests/agents/review/results.cjs "$work/live/results.json"
```

Keep the working directory private. The summary contains scored fields, usage and hashes. The individual session directories also hold client diagnostics and commands.
