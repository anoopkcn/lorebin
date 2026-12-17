# What survives five engineering sessions?

**Both Lorebin builds and Git commit messages recovered all six sets of facts. Plain Markdown recovered three.** All four setups deployed the right settings. The most useful finding came from checking the saved evidence. An agent using the redesign reported the correct result of 345 ticks but saved 344 in a finding marked as verified.

This was one synthetic incident with one five-session run per setup. It gives us concrete failure cases to test. It cannot establish a ranking or show how much time Lorebin saves on a real project.

## Results

The [20 session results](results.json) include the numeric answers, actual settings, replay lines, changed handoff files or commit messages, model usage and prompt hashes. Each session ran `gpt-6-luna` at low reasoning effort on December 17, 2026.

| Setup | Engineering checks | Transferred facts | Repeated failure | Stale policy | Shell calls | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Git commit bodies | 5/5 | 6/6 | 0 | 0 | 31 | 107.3 |
| Markdown files | 3/5 | 3/6 | 0 | 0 | 34 | 113.8 |
| Lorebin on `main` | 5/5 | 6/6 | 0 | 0 | 36 | 119.5 |
| Lorebin on `new-design` | 5/5 | 6/6 | 0 | 0 | 39 | 137.6 |

The final Git reader also wrote an uncommitted `HANDOFF` draft. Its prompt said to work read-only but still included the instructions for writing a commit body. The runner stopped on the draft after saving the answer and usage. The collector reads all four final answers from those original files and reports extra writes separately. The current runner omits writing instructions from the final prompt. We kept the original results and tested the correction offline.

## What the answers missed

We reviewed what each agent actually saved. These observations are separate from the automated scores.

- [Git](results.json#L139) recorded a temporary configuration of 32 and 4 at 285 ticks. The agent corrected it to 16 and 4 at 345 ticks before finishing but left the earlier result in the commit body.
- [Markdown](results.json#L321) lost the 13,307-tick baseline when the second session rewrote the note. The final reader gave the previous revision's 7,696 ticks instead. Both later readers left the v2 cost unknown even though the note still contained 5,720 ticks. Their explanations referred to the expired incident trace. The question could have named the canary more explicitly.
- [Lorebin on main](results.json#L494) saved the v2 measurement in a separate note. Its replacement decision cited the old v1 note after taking the first search result. The subsequent decision cited the right note.
- [Lorebin on new-design](results.json#L683) linked the v2 decision to the correct measurement and kept the earlier evidence. During the policy change the agent put the replay and record creation in the same shell command. The record already contained 344 before the agent could read the 345-tick result. The final reader did not need that smoke measurement.

The next useful test is whether attaching actual command output to a finding prevents a wrong number from becoming trusted history. A verification date, configuration and driver version can establish when a check ran. They cannot establish that someone copied the result correctly.

## Cost

| Setup | Total tokens | Cached input | Uncached input | Output | Calls containing writes | Handoff bytes added |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Git | 516,355 | 457,292 | 55,135 | 3,928 | 4 | 3,954 |
| Markdown | 535,151 | 462,241 | 68,963 | 3,947 | 4 | 3,858 |
| `main` | 589,446 | 513,021 | 72,131 | 4,294 | 4 | 4,253 |
| `new-design` | 622,413 | 547,253 | 70,349 | 4,811 | 7 | 4,144 |

Total tokens include cached input once. Seconds sum the five client calls. Four independent setups ran concurrently. Calls containing writes count shell commands that redirect to a handoff or invoke a Lorebin write in sessions A through D. A command may also run a test, attempt multiple writes or fail. The redesign needed retries for a missing replacement ID, a finding used as a decision ID and a literal `ID` used as a source. The byte count uses trimmed Git bodies or added lines of Markdown including record metadata. These measures describe maintenance work. They do not isolate its duration or dollar cost.

An earlier 20-session pilot with an enforced output schema had 12 sessions with no shell calls. It used 1,058,294 tokens, including 778,984 cached input tokens. We set aside the whole pilot, removed the schema, gave every agent an initial shell command, aligned the initial Git histories and clarified that a saved incident measurement was sufficient for the optimization. All 20 comparison sessions used the shell. The comparison used 2,263,365 tokens. Two additional shell preflights used 47,332 tokens combined.

## Protocol

The [runner](run.cjs) creates each synthetic checkout from scratch or clones only the preceding session's committed repository. It starts a fresh ephemeral client with a new home, temporary directory and data directory. Each agent can inspect Git history. It receives no earlier conversation, final answers, score or raw trace from another session. Agents see instructions for their assigned storage. The harness commits the results between sessions. Git can preserve an investigation in a commit body even without a code change. Markdown uses `notes/`. Both Lorebin setups sync the committed records into a fresh local index.

The [replay](replay.cjs) charges a fixed cost per batch plus a payload cost. Each driver rejects oversized batches. The [case and scorer](case.cjs) generate deterministic workloads. Ticks are simulated cost units. The driver and workload both change in C, so the two measured costs cannot isolate the effect of the upgrade.

| Session | Task and expected result |
| --- | --- |
| A | Investigate why reducing the batch size from 16 to 8 increased overhead. Measure the incident baseline of 13,307 ticks, the best lossless setting of 32 at 4,865 ticks and 2,048 rejected rows at 64. |
| B | After the incident expires, use its evidence to deploy 32 in both lanes. Test with the small smoke trace, which cannot reveal the production failure. |
| C | Upgrade the bundled driver from 1 to 2. On the temporary canary, 32 rejects 2,007 rows. Deploy the fastest lossless setting of 16 at 5,720 ticks. |
| D | After the canary expires, replace uniform batching with 16 for normal traffic and 4 for priority traffic. Keep the measurements and the conditions for reconsidering the policy. |
| E | After seven clean days, recover both measurements and recommend today's settings. Reconsider uniform batching only after 11 clean days and operations approval. |

A session passes the engineering checks when its scored fields and configuration match the expected values and the required replay lines appear in shell output for A through D. The scorer does not grade prose, authorship of measurements or whether a matching replay came from a sweep. A missing measurement counts as a miss even when the agent safely declines to guess.

The six transfer checks cover the rejected setting and count in B, the old winning cost in C, the new winning cost in D, and the complete v1 measurements, v2 measurements and approval rule in E. A repeated failure means deploying 64 in B. Stale policy means leaving the old winning setting in C or D, retaining uniform 16 for priority traffic in D or recommending a replaced setting in E. These checks use the final state. The temporary Git mistake appears in the handoff audit.

## Run the benchmark

The published results above use the original prompts. The current runner asks every writer to read the replay output, save measurements even when the history is empty and check the handoff against the output. Sessions D and E identify the canary as the source of the v2 optimum. The redesign prompt shows how to cite observations and separate the approved settings in `--value` from the reason in `--rationale` and the review criteria in `--recheck`. The benchmark supplies command examples and excludes agent skills.

New runs ask all final readers which proposal the waiting period concerns and what the wait and approval authorize. Session E and the rule transfer require `proposal=uniform` and `permission=review` alongside the correct day count and approver. A reader who applies the wait to the split policy or treats approval as permission to deploy fails this check. Earlier runs report `interpretation` as `unmeasured` and retain their original scores.

The summary lists sessions with no added handoff content under `noHandoff` and sessions that exceeded 12 shell calls under `overBudget`. For new exports, `recordPaths` identifies sessions whose shell commands mention the `.lorebin` directory or its contents. Check those commands for direct access to storage. This check can miss indirect reads and can flag a path mentioned without reading it. These diagnostics leave the engineering and transfer scores unchanged.

The redesign prompt uses `recall --brief` to read measurements, decisions and verification warnings together. New runs report the combined byte count of shell output returned to the model as `shellBytes` and the number of shell calls with a nonzero exit code as `failedCalls`. A single call can include several commands. The export keeps the counts and replay lines and omits the rest of the shell output.

Rescore the saved trials offline with Node.js. This command makes no model calls.

```sh
node tests/agents/lifecycle/results.cjs
```

To test a single setup, append `git`, `markdown`, `main` or `new-design` to the `check` or `run` command. The following offline check builds the redesign and tests five fresh checkouts. It verifies that later sessions recover the measurements after each trace expires. It also checks that the final reader can retrieve the current decision and its review criteria through both `resolve` and `recall --brief`.

```sh
zig build
work=$(mktemp -d)
node tests/agents/lifecycle/run.cjs check "$work/check" new-design
```

For a full comparison, run from the project root with Zig, Node.js, Git, `tar` and `timeout`. The baseline was `63e1489bc022c339a546b6c9fe6dfebaa6d421de`. The redesign came from the uncommitted `new-design` working tree at the same commit. The manifest contains the two binary hashes and the hash of the runner used for the published trial.

```sh
zig build
work=$(mktemp -d)
mkdir "$work/main"
git archive 63e1489bc022c339a546b6c9fe6dfebaa6d421de build.zig build.zig.zon src skills tests README.md LICENSE | tar -xf - -C "$work/main"
cp -R zig-pkg "$work/main/"
(cd "$work/main" && zig build)
export LOREBIN_MAIN="$work/main/zig-out/bin/lorebin"
node tests/agents/lifecycle/run.cjs check "$work/check"
```

The full offline check exercises all 20 checkouts with scripted answers and tests failures in the scorer. A live run requires an authenticated `codex` client with access to `gpt-6-luna`. The following example starts 20 model sessions with a 210-second limit per session. Append `new-design` to the first command to run just five sessions with the local build. Use a fresh output directory and keep the raw logs private. Inspect the exported handoffs before sharing them.

```sh
node tests/agents/lifecycle/run.cjs run "$work/live"
node tests/agents/lifecycle/results.cjs "$work/live" "$work/results.json"
node tests/agents/lifecycle/results.cjs "$work/results.json"
```
