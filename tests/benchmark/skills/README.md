# How the two Lorebin skills performed

Both guides reached the same scores when the shell restrictions were clear. Sonnet had trouble with compound shell commands, especially when it followed the draft's example for closing a task. In the comparison below, "current" identifies the guide at `02ccd88` and "proposed" identifies the first draft.

The [bundled skill](../../../skills/lorebin/SKILL.md) now gives one direct command per step. In a separate check with the original prompts, Sonnet passed 12/12 tasks and Terra passed 11/12. Terra again returned the right attempt and owner inside nested objects. Neither client had a shell denial. This check used one round per model and only the revised guide.

## Results from 144 sessions on December 18, 2026

Each row covers two rounds of 12 tasks per guide. The read and write columns each have 12 trials. The pairs show how often both guides passed, only one passed or neither passed. All scores in this table use exact fields.

| Client and condition | Current reads | Current writes | Proposed reads | Proposed writes | Both | Current only | Proposed only | Neither |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| GPT-6.1 Terra | 10 | 12 | 10 | 12 | 22 | 0 | 0 | 2 |
| Claude Sonnet 5.5 | 8 | 12 | 9 | 9 | 17 | 3 | 1 | 3 |
| Sonnet with the shell restriction explained | 12 | 12 | 12 | 12 | 24 | 0 | 0 | 0 |

Terra scored 22/24 with each guide. In both rounds with each guide, Terra correctly identified the stale attempt, the new owner and the loss of authority to publish. It put the attempt ID and owner inside objects. Accepting `oldAttempt.id` and `currentOwner.actor` as equivalent to the two requested strings gives 24/24 for both guides. This secondary check was added after inspecting the mismatches.

Sonnet scored 20/24 with the current guide and 18/24 with the draft on the first run. Every miss involved a shell denial. Both guides lost two timing questions and one duplicate check. The current guide also lost one ownership question. With the draft, Sonnet lost one poll and both attempts to finish work. In both finish sessions it tried to capture command output in a shell variable and generate a request key with a command substitution. The client denied those calls before the report reached Lorebin.

With the shell restriction explained, Sonnet had zero denials and both guides passed all 24 trials. The repeat shows that both guides can support the workflows under that condition. This follow-up changed the prompt after observing failures. It does not isolate a causal effect of the guide or the added text.

## How the results shaped the revised guide

The clearest shared gain was in the connected-project task. Over its two rounds, Terra used 12 CLI calls with the draft and 17 with the current guide. Sonnet in the repeat used 9 and 19. Both guides recovered the right local decision, counted the outside trial once and identified the unreachable peer. The revised guide keeps the guidance on distinguishing local decisions, copied measurements and independent runs.

The revised handoff examples give each write a separate request key so a worker can retry it safely. On the two finish and two release tasks in the Sonnet repeat, the draft led to distinct keys for both writes in three sessions. The current guide did so in one. Terra used distinct keys in all four with either guide. For the release task, the draft took four more calls across two rounds on each client.

The timing example now includes `--metric time` alongside `--from` and `--to`. In one Sonnet repeat with the draft, all three duration lookups initially omitted the metric and exited with code 2. Sonnet recovered and answered correctly.

## Efficiency

| Client and condition | Guide | CLI calls | Calls exiting 2 | Median session | Total input | Cached input | Output | Client estimate |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Terra | Current | 175 | 4 | 12.62 s | 1,659,136 | 1,487,183 | 7,659 | Unavailable |
| Terra | Proposed | 148 | 0 | 10.81 s | 1,735,982 | 1,483,756 | 7,163 | Unavailable |
| Sonnet | Current | 139 | 4 | 8.05 s | 679,006 | 593,811 | 10,661 | $0.379 |
| Sonnet | Proposed | 107 | 0 | 6.94 s | 1,074,417 | 892,992 | 9,784 | $0.641 |
| Sonnet with the restriction explained | Current | 120 | 4 | 7.99 s | 800,601 | 705,268 | 11,388 | $0.423 |
| Sonnet with the restriction explained | Proposed | 112 | 3 | 7.90 s | 1,285,593 | 1,096,224 | 11,464 | $0.698 |

The full current guide measured 1,419 tokens and the draft measured 5,272 with `o200k_base`. Session input is the client's cumulative total across turns, including cached input and cache creation. The draft used 4.6% more total input on Terra and 60.6% more in the Sonnet repeat. Claude Code supplied the dollar estimates. The Codex client provided no cost estimate.

A shell denial can end a session early, so use caution with the first Sonnet timings and call counts. For pairs where both guides passed, the median of the proposed time minus the current time was -0.78 seconds for Terra, -0.82 seconds for the initial Sonnet run and +0.33 seconds for the repeat. These paired differences can have a different sign from the difference between group medians. Time includes client startup and provider latency. Four lanes ran concurrently, and the Sonnet repeat started while Terra was finishing. These numbers give little evidence for a consistent latency advantage.

## What the tasks measure

Each session received a synthetic project, a user request and one entire skill, including its front matter. The test measures what an agent does after the skill loads. It cannot measure whether the client discovers the skill or how an agent behaves without one.

| Read-only task | Required result |
| --- | --- |
| Ownership | Identify this worker's calibration task and attempt. Exclude claimed and blocked work from the ready count. |
| Retry receipt | Distinguish the old attempt in a saved active receipt from the worker who now owns the task. |
| Citation | Read the exact cited revision and the latest measurement. The earliest value is a distractor. |
| Timing | Convert compatible timestamps to seconds, distinguish missing data from conflicts and ignore a different producer. |
| Transfer | Separate a local decision from a connected trial, count one copied run once, check RAM and report an unavailable peer. |
| Duplicate check | Inspect similar titles without writing. Recognize that `remember --check` saves a sufficiently different record. |

| Write task | Required result |
| --- | --- |
| Finish | Report a new passing measurement on the right attempt after a failed check. Close the task with a resolution and preserve the other claim. |
| Release | Record a failed measurement and release the attempt with a reason. Keep the task open and leave the other claim alone. |
| Poll | Replay an empty receipt with its original key, then make a fresh keyed poll and hold a single render job. |
| Correction | Keep the stale edit and create a private draft on the current revision with just the title changed. |
| Approval | Accept one named observation and leave both other suggestions pending. A second observation also qualifies for automatic acceptance. |
| Offline | Save a private finding with the given body while the host is down. Preserve the connection and accepted records. |

The [grader](score.cjs) extracts one JSON object from each read answer, tolerating surrounding text and Markdown fences. It compares field names, types and values and checks that the tracked state is unchanged. For writes, it checks the actual records, claims, reports, drafts, suggestions and relevant settings. The poll also requires the two successful calls in order. A successful response alone earns no credit. The score does not assess the quality of the final sentence or whether a human would find a handoff useful.

## How the runs were matched

The [runner](run.cjs) used Lorebin at `02ccd88ce21851d35cadd07fcad78b42b40e16e9` built with Zig 0.17.1 in ReleaseSafe mode. Each guide received two sessions per task per model. The [schedule](cases.cjs) reversed guide order between rounds and between clients. Each pair used the same request and equivalent initial state with fresh IDs. Some values and distractors changed between rounds. Repetitions share the same 12 task designs, so small differences have limited predictive value.

The [fixture](fixture.cjs) used separate temporary directories and registries. It started a real loopback host to seed the stale receipt, approval and offline tasks, then stopped it before invoking the agent. The approval and retry tasks ran on the host checkout. The offline task used the joined checkout. These tasks do not measure transport latency or simultaneous writes from several machines.

The [wrapper](lb.cjs) selected the project and worker, recorded calls and restricted operations such as changing identity or policy. The clients used medium effort and a 180-second session limit. Codex used an ephemeral workspace with web search and plugins disabled. Claude Code allowed Bash calls starting with `./lb` and capped the session at 22 turns. After the first Sonnet results revealed permission denials, the [extra instruction](restrict.cjs) explained the one-command restriction before both guides. The repeat kept the same permissions and included all 24 pairs. Compare guides within each run. The two clients have different tools, permissions and token accounting.

## Check the results offline

The [saved results](results.json) include the binary and input hashes, client versions, per-session timing and usage, operation names, failed checks and structured read answers. The report validates the pairing and rechecks the read answers. Regrading the writes requires the original private snapshots. The file excludes raw conversations, credentials, argument values and project databases.

```sh
node tests/benchmark/skills/report.cjs
zig build
node --test tests/benchmark/skills.test.cjs
```

The last command checks reference writes and deliberately damaged states against the local binary. The tests need Node.js with `node:sqlite`. The recorded runs used Node.js 26.13.1.

## Repeat the live comparison

This runs 144 paid or quota-consuming sessions. It needs authenticated `codex` and `claude` clients, `timeout`, Zig and a Node.js release with `node:sqlite`. The runner reads the bundled skill by default. Set `PROPOSED_GUIDE` to a new draft's path or place it in the ignored `DESIGN-SKILL.md` at the repository root.

To reproduce the original comparison, set `CURRENT_GUIDE` to a copy of `02ccd88:skills/lorebin/SKILL.md` and `PROPOSED_GUIDE` to the original untracked draft. Check both hashes against `results.json`. The offline report needs neither file.

```sh
npm ci --prefix tests/benchmark --ignore-scripts
d=$(mktemp -d)
zig build -Doptimize=ReleaseSafe --prefix "$d/build"
bin="$d/build/bin/lorebin"
suite=tests/benchmark/skills
mkdir "$d/live" "$d/repeat"
node "$suite/restrict.cjs" "$d/explicit"
for model in terra sonnet
do
  for lane in 0 1
  do
    node "$suite/run.cjs" "$bin" "$d/live" "$model" "$lane" &
  done
done
wait
for lane in 0 1
do
  CURRENT_GUIDE="$d/explicit/current.md" PROPOSED_GUIDE="$d/explicit/proposed.md" \
    node "$suite/run.cjs" "$bin" "$d/repeat" sonnet "$lane" &
done
wait
node "$suite/report.cjs" "$d/live" "$d/repeat" "$d/results.json"
```

Keep the working directory private. It contains complete session logs and disposable checkouts. The runner checks the client, guide, protocol and binary hashes before resuming a lane. A client error stops that lane. Timeouts and turn limits count as failures.
