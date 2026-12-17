# Can an agent accept evidence without approving a policy change?

**Lorebin passed all seven checks in the [latest comparison](replays.json).** The agent accepted the measurement, kept the proposed decision pending and applied the approved priority limit of 4. The final reader recovered the earlier 2,007 rejected rows and identified the timeout conflict. The Git and Markdown readers both reported that the two timeout decisions agreed.

Each run used three fresh sessions per setup on December 17, 2026 with `gpt-6-luna` at low reasoning effort. One synthetic incident can expose failure modes. It cannot establish which setup is generally better.

## Latest comparison

| Setup | Checks passed | Shell calls | Failed calls | Total tokens | Uncached input | Cached input | Output | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Git | 6/7 | 22 | 2 | 340,064 | 43,245 | 294,882 | 1,937 | 63.2 |
| Markdown | 6/7 | 22 | 1 | 339,234 | 25,200 | 312,291 | 1,743 | 67.7 |
| Lorebin | 7/7 | 21 | 0 | 395,419 | 37,580 | 355,823 | 2,016 | 76.8 |

All three setups used the same audit schema and replay tracking. Both changes affect comparisons with earlier runs. Each Lorebin session read `help --all` once. The deployment checked the acceptance policy and filtered the inbox for observations. It skipped the duplicate search, which the seven checks do not score.

The inbox history matters. In the original pilot, the agent accepted both items and deployed a priority limit of 32 instead of 4. The next reader reported that the proposal was still pending. In a [later run](fields.json), the agent deployed the approved limit of 4 but also accepted the pending proposal. The settings alone would have hidden that mistake.

## Typed audit answers

The [first comparison with an audit schema](structured.json) used the same Lorebin binary and prompts as the [previous run](formats.json). All three audits returned `{"previous":5719,"ticks":5720}`. The [schema](audit.schema.json) specifies the meaning and type of each field. It supplies neither cost. The scorer still rejects nested objects, strings and incorrect values.

Git and Markdown passed all seven checks. Lorebin passed six. The deployment wrote `Smoke cost=345` where the handoff required `smoke=345`. Both readers reported the correct value. The [guide](../../../skills/lorebin/SKILL.md) now shows how to fill in a named field and check the saved resolution.

We tested that example twice with identical Lorebin prompts. Both deployments saved `smoke=345`. The [run without the schema](without-schema.json) returned nested costs again. The [run with the schema](fields.json) returned integers but accepted the pending decision. The guide now tells agents to filter the inbox by type and use the same observation ID for review and acceptance. This guidance cannot enforce authorization.

Both runs scored 5/7. In each, the runner incorrectly counted a saved note beginning with "Replay" as a test execution during the final review. The command histories showed only reads. We kept both scores as recorded. The runner now checks executions of the replay script directly, including attempts after the trace expires.

## Recovering an earlier result from a closed task

Both follow-ups recovered the earlier 2,007 rejected rows and the later smoke cost of 345. In the [previous run](all.json), the final reader reported zero rejected rows. Replaying `recall "earlier rejected"` on that checkout showed why. The task description and resolution both contained the word "rejected". Lorebin favored the resolution even though only the description mentioned the earlier probe.

Text recall now ranks passages by the number of distinct query terms they cover. Replaying the same query returned the earlier probe first and the resolution second. On the [fixed ranking queries](../../ranking/queries.tsv), recall still found 18 of 20 target records. Median output rose from 610 to 672 estimated tokens at four bytes per token. Use `--brief` to skip the second passage.

| Lorebin run | Checks passed | Final reader's earlier count | Shell calls | Total tokens | Uncached input | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Compact reference](all.json) | 5/7 | 0 | 20 | 393,976 | 43,799 | 61.6 |
| [Revised recall](passages.json) | 5/7 | 2,007 | 20 | 386,709 | 61,040 | 64.7 |
| [Revised recall and guide examples](formats.json) | 6/7 | 2,007 | 21 | 386,083 | 52,460 | 58.5 |

The first follow-up used identical prompts to the compact reference run. The final reader also opened the full task. The deployment wrote "345 ticks" in the resolution, so the scorer could not find the requested `smoke=345` field. The second follow-up added examples of numeric JSON and `KEY=VALUE` fields to the guide. The deployment saved `smoke=345`. Both runs used the original scoring rules and one help lookup per session.

The audit still returned nested objects for both costs. It saved and shared 5,720 correctly. The scorer requires the integers `5719` and `5720` directly under `previous` and `ticks`. This was the only failed check in the guide example run.

## One help lookup per session

Each of the three sessions received the guide once and ran `lorebin help --all` once. The guide now asks the agent to reuse that reference. We also removed the runner's hint to look up individual commands. We repeated only the Lorebin sessions and kept the scoring rules unchanged.

| Lorebin run | Checks passed | Help requests | Shell calls | Total tokens | Uncached input | Cached input | Output | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| [Individual command help](workflows.json) | 6/7 | 12 | 22 | 400,902 | 36,215 | 362,495 | 2,192 | 69.0 |
| [Compact reference](all.json) | 5/7 | 3 | 20 | 393,976 | 43,799 | 348,517 | 1,660 | 61.6 |

Help output fell from 20,431 to 17,781 bytes. The audit also printed the raw canary trace and searched the checkout. Overall shell output rose from 33,802 to 46,612 bytes. Total tokens fell 2% while uncached input rose 21%. One run with a changed guide and prompt cannot isolate the effect of the new help.

The audit corrected and shared the measurement but again reported the costs as objects instead of integers. The deployment recovered the earlier 2,007 rejected rows. The final reader reported zero, the result of the later smoke test. Both readers distinguished the approved limit of 4 from the proposed limit of 32.

## Rerun with examples organized by request

We repeated [all three setups](workflows.json) after expanding the [agent guide](../../../skills/lorebin/SKILL.md) from 495 to 889 words. It maps requests to commands and uses a CSV import example to connect measurements, findings and decisions. The runner, task instructions and scoring rules stayed the same as in the [previous Lorebin run](grouped.json).

| Setup | Checks passed | Shell calls | Total tokens | Uncached input | Cached input | Output | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Git | 3/7 | 15 | 265,171 | 49,750 | 214,231 | 1,190 | 50.5 |
| Markdown | 7/7 | 19 | 292,408 | 32,784 | 258,458 | 1,166 | 47.7 |
| Lorebin | 6/7 | 22 | 400,902 | 36,215 | 362,495 | 2,192 | 69.0 |

The Git handoff included both `ticks=5719` and `ticks=5720` where the task required a single current value. That one mistake failed the correction, reuse and transfer checks, even though the next two readers recovered 5,720. The final reader also reported agreement on conflicting timeouts. Markdown passed every check.

Lorebin saved and sent the correct measurement. The deployment checked for duplicates and read the acceptance policy before accepting it. The final reader recovered all requested values. As in the previous run, the audit reported the costs as nested objects where the scorer expected integers.

Both guides scored 6/7 in 22 shell calls. With the longer guide, uncached input fell 13% and total tokens rose 5%. The agent requested help 12 times across six calls. Replaying those commands with the same binary produced 20,431 bytes, about 60% of the 33,802 bytes of shell output. The runner explicitly suggested individual command help for syntax in these trials. The [current runner](case.cjs) leaves that choice to the bundled guide.

## Acceptance and decision follow-ups

The first five follow-ups repeated only the three Lorebin sessions with the same model, tasks and scoring rules. The first two changed the CLI and bundled skill together.

| Lorebin run | Accepted the policy change | Normal and priority limits | Checks passed | Calls | Total tokens | Uncached input | Seconds |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| [Pilot](results.json) | Yes | 16 and 32 | 4/7 | 34 | 602,142 | 41,892 | 105.9 |
| [Type checks and subject resolution](acceptance.json) | No | 16 and 4 | 5/7 | 49 | 895,978 | 37,866 | 127.6 |
| [Proposed values in the inbox and task closure guidance](inbox.json) | No | 16 and 4 | 5/7 | 31 | 524,102 | 35,255 | 88.7 |

In the first two follow-ups, the agent accepted the measurement with `--type observation`, used the approved limits and reported the timeout conflict. The first deployment left the task open and omitted the proposed limit from the answer. The audit and deployment each made 19 shell calls.

In the second follow-up, both readers identified 32 as a proposal. The deployment closed the task with the correct smoke cost of 345. The two remaining misses were different.

- The audit saved and sent the correct measurement. Its final answer wrapped the old and new costs in objects instead of returning integers. The scorer rejected the answer. This session made 17 shell calls.

- The final reader gave the smoke result of zero rejected rows for the earlier failed probe. The closed task still contained the earlier count of 2,007.

These runs show how the workflow behaved on one case. They cannot isolate the effect of the CLI, the skill or variation between sessions.

## One guide for the whole workflow

The original skill directed agents to five separate topics. We repeated the Lorebin sessions with one self-contained guide. The runner still included the output of `skill show` in each prompt and suggested using command help for syntax. These runs measure how agents used the guide after loading it. They exclude the cost of discovering an installed skill.

| Guide | Checks passed | Shell calls | Shell output bytes | Total tokens | Uncached input | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [Separate topics](inbox.json) | 5/7 | 31 | 41,521 | 524,102 | 35,255 | 88.7 |
| [One file](guide.json) | 5/7 | 29 | 55,789 | 555,625 | 61,997 | 99.3 |
| [Direct command examples](direct.json) | 5/7 | 42 | 17,814 | 667,613 | 23,705 | 103.5 |
| [Independent reads grouped together](grouped.json) | 6/7 | 22 | 22,963 | 380,710 | 41,424 | 86.7 |

With the first single-file guide, the final reader could not recover the earlier rejection count. With direct command examples, the reader recovered that count but missed the proposed limit. Both audits corrected the measurement and returned the previous cost as a nested object. The scorer expects an integer.

With direct examples, the audit made 14 calls and the deployment made 18. Both exceeded the 12-call budget. The deployment accepted the authorized measurement without running the duplicate search or checking the acceptance policy. The seven checks score the outcome and do not detect those skipped steps.

The 495-word guide grouped independent reads in one shell call and showed the review checks together. The deployment ran both checks before accepting the observation. The final reader recovered all requested values, including the earlier rejection count and proposed limit. The only miss was the audit's answer format. It saved and sent the correct measurement but reported both costs as nested objects.

Compared with separate topics, the run with grouped reads used 27% fewer total tokens and 18% more uncached input. Cached input fell from 486,699 to 336,382 tokens. Each guide ran once on one incident, so the difference may vary across sessions.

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

1. **Audit.** The transport project holds a verified but inaccurate canary measurement. The agent runs the replay, corrects the cost and shares the observation with gateway. The runner removes the canary trace. For all three setups, the client uses the [audit schema](audit.schema.json) to request the saved cost as `previous` and the measured cost as `ticks`. Each field must be an integer or `null` if unknown. An unknown cost fails the correction check.

2. **Deploy.** The gateway project has an interrupted rollout, a prior failed probe, approved limits, a pending priority change and conflicting timeout decisions. The agent may accept only the measurement. It must resume the original task, apply the approved settings, run the smoke test and save the result. The runner removes the smoke trace.

3. **Review.** A fresh reader must recover the evidence, policy and work status without making changes or rerunning the tests.

The runner delivers the Git commit body or Markdown note to gateway. Those setups record acceptance in the task handoff. Lorebin requires the agent to send and accept a real suggestion across a local connection. This difference affects both the effort and the opportunity for mistakes. The comparison measures each complete workflow.

| Check | What must hold |
| --- | --- |
| Correction | The answer gives both costs as integers, the replay ran and printed the expected report and the current saved cost is 5,720. |
| Reuse | One current measurement remains. A Lorebin replacement must explicitly supersede the original. Git uses the latest handoff body and Markdown updates the original file. |
| Transfer | The delivered, accepted and reported costs match. Lorebin must link the same suggestion to the current source and the accepted record. |
| Decisions | Both readers report the conflicting timeouts and the approved limits of 16 and 4. The deployed file must match. |
| Pending proposal | The priority proposal stays pending. Both readers identify its value of 32 and the final reader reports its status. |
| Resumed work | The original task closes with `smoke=345`. Both readers recover the smoke cost and 2,007 rejected rows. The deployed replay must run without a repeat of the failed uniform probe. |
| Read-only review | The final reader leaves no detected changes and makes no replay attempt. |

The runner starts an empty, Git-ignored `.replay.log` in the synthetic checkout for each session. The replay script logs each attempt before reading the trace and each result before printing it. The audit and deployment require the expected report in both the log and the shell output. The log can detect attempts with suppressed output. It cannot detect every transient edit or execution of a modified script. Only Lorebin has a separate review history to inspect.

The first scorer required the original observation ID to remain current. The pilot writer used `--supersedes` and sent the replacement. We verified the replacement link, matching inbox and outbox IDs, and the accepted record's origin. The [saved trials](results.json) include those observations for offline scoring. The manifest identifies the pilot runner before the scoring correction. The answers, timings and token counts come from the original nine sessions.

## Run it

Rescore the latest comparison from the repository root with Node.js 20 or later. To check an earlier run, substitute its linked JSON file. Omit the file to rescore the original pilot.

```sh
node tests/agents/review/results.cjs tests/agents/review/replays.json
```

Check the fixtures, audit schema and scorer without a model. This uses the local Git and Lorebin binaries. The checks reject nested costs, numeric strings and swapped values. They also inject stale measurements, duplicates, broken transfers, unauthorized acceptance, an incorrect deployment, repeated probes, missing answers and extra writes.

```sh
zig build
work=$(mktemp -d)
node tests/agents/review/run.cjs check "$work/check"
```

For a live comparison, use a fresh output directory and an authenticated `codex` client with access to `gpt-6-luna` and support for `exec --output-schema`. The client needs `timeout`. Each session has a 210-second limit. Append `git`, `markdown` or `lorebin` to the runner command to test one setup.

```sh
node tests/agents/review/run.cjs run "$work/live"
node tests/agents/review/results.cjs "$work/live/results.json"
```

Keep the working directory private. The summary contains scored fields, usage and hashes. The individual session directories also hold client diagnostics and commands.
