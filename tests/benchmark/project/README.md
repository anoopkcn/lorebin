# What does Lorebin add when an agent already has Git?

Sonnet 5.5 and GPT-6.1 Terra recovered past measurements in **5 of 12 attempts with Git and 12 of 12 with Lorebin**. They answered the remaining 48 attempts correctly in every setup. Each model attempted the same 30 read-only tasks in three setups, with a fresh checkout for each attempt. The [results](RESULTS.md) and [chart](../../../website/assets/project.svg) cover all 180 sessions.

Adding a guide increased the number of sessions with an attempted lookup from 25 of 60 to 60 of 60. The score was already 60 of 60 with records alone. Median calls on the questions each model solved in all three setups stayed at four for Sonnet and three for Terra. Median time rose for one model and fell for the other.

| Setup | What the agent can use |
| --- | --- |
| Git | Source, tests, docs, local Git history and the built CLI |
| Git + Lorebin | The same checkout plus the 137 original records, a local index and a short description of the available commands |
| Git + Lorebin + guide | The same records and command description plus the four steps from the updated skill's "Investigate or change code" section |

No setup supplies lookup results. Agents decide which tools to call. The original source includes an earlier guide in all three setups. The last setup tests adding the new instructions to the prompt. It does not test whether a client discovers an installed skill.

## Tasks and grading

We wrote [the questions, proposed changes and answer key](cases.cjs) from Lorebin's development history. Each model gets one attempt per setup, with all six possible setup orders used five times per model. The same task runs three times in succession in separate client sessions.

| Tasks | What the agent does |
| --- | --- |
| 10 diff reviews | Review an unstaged edit to the real code. The proposals include regressions and changes that preserve behavior. |
| 10 investigations | Trace checkout selection, suggestion recovery, verification, search and other behavior through the source and documentation. |
| 6 measurements | Recover specific outcomes from earlier experiments. Some figures survive only in the project records. |
| 4 uncertainty checks | Identify unsupported production claims or measurements. Two questions also ask for a known value. |

The [grader](score.cjs) compares a single JSON object with the answer key. Field order does not matter. All requested fields must be present, with exact integer values or explicit nulls. Extra fields, an invalid response, a timeout or a turn limit fail the task. The score measures the answer. It does not establish that the agent's reasoning or citations were correct.

The parser accepts surrounding prose only if it contains no other braces. All 180 replies parsed successfully.

The agents did not implement patches in this comparison. The [earlier 24-session study](../history/README.md) includes two tasks where the agents wrote code and ran tests.

## How we isolated the records

The [fixture builder](fixture.cjs) uses [commit f3bdf13](https://github.com/anoopkcn/lorebin/commit/f3bdf135f9cfe85ad5ac169ea5d4309ddd838b38). It removes the root `.lorebin` directory from the entire exported history in every setup. This rewrites commit IDs and drops commits that only changed records. Both the Git and Lorebin checkouts have the same 315 remaining commits. Documentation links, record IDs in commit subjects and explanations already in the source stay in place. Following a documentation link in the Git setup can lead to a missing file.

The builder checks the exported tree, refs and reachable objects and verifies that the record path has no history. It extracts the original records from the same commit separately. For the two setups with memory, the [runner](run.cjs) copies the records into a fresh trial and runs `./lb sync` before the clock starts. Every setup uses the same candidate executable as `./lb`. The historical checkout contains neither these questions nor the records from the current development session.

The collector checks the prompt, Git revision, patch, staging area, untracked source files, binary and record text. It replays the client events to verify the recorded answers and tool counts. The [published data](results.json) includes the setup order, answer fields, elapsed times, tool counts, client versions, guide excerpt and hashes. Raw sessions stay outside the repository.

## Interpreting calls and time

Time runs from client launch to exit. It includes model latency and tool execution. It excludes preparing the checkout, building the index, grading and any pause between trials. Creating and maintaining records also takes time, which this comparison does not measure.

The chart uses the median calls and seconds for tasks a model solved in all three setups. That set can differ by model. The report also gives all-attempt totals, timeouts and the number of questions gained and lost in each pair of setups. A client may group several commands into a single tool call. Compare a model with itself.

| Model | Client and call counter |
| --- | --- |
| Sonnet 5.5 | Claude Code with medium effort and up to 22 turns. Count tool requests. The client can deny commands outside its allowlist. |
| GPT-6.1 Terra | Codex CLI with medium effort and a read-only sandbox. Count completed tool calls, including a single call that batches commands. |

The runner used a 180-second timeout per session. The two clients ran concurrently with at most one active session per client. A memory lookup counts an explicit command or record path in a tool request. A request can fail, and indirect access can go undetected. A change in the answer need not come from a lookup.

This is a development benchmark on one repository. We used the questions to inspect ranking while working on retrieval. We also ran a pilot on the tag filter to check client access before freezing the build. The pilot is excluded. The 180 sessions cover 30 distinct tasks. Changes in latency, caching and model behavior can affect individual pairs.

All timed sessions used the build identified by `fixture.binary` in the data. Later fixes handle repeated names and their citation order in a diff, files where only the timestamp changed, punctuation after a quoted file location and record IDs in requests for a particular response format. We compared the frozen build with the corrected build on all 30 questions and 10 diffs. The text and JSON outputs were identical.

The published data retains the original runner hash. After collection we limited the runner to these two clients and replayed all 180 sessions. The prompts, session order, tool counts, answers and serialized results matched the original audit byte for byte.

## Check retrieval without running an agent

The [lookup comparison](lookup.json) runs four wordings of each problem through `recall --brief` and the ten patches through `review --diff`. The reference build is the CLI from `f3bdf13`. The new build includes the fixes made after the timed sessions began. For each task, we checked for any designated source ID in the results. A matching record might cover only part of the task. A different record might also be useful.

| Lookup | First before | First after | First three before | First three after |
| --- | ---: | ---: | ---: | ---: |
| Full question | 21/28 | 26/28 | 24/28 | 27/28 |
| Question without answer field names | 21/28 | 26/28 | 24/28 | 27/28 |
| Question with review and formatting instructions | 17/28 | 26/28 | 18/28 | 27/28 |
| Whole agent prompt | 4/28 | 10/28 | 9/28 | 17/28 |
| Proposed diff | 3/10 | 5/10 | 7/10 | 8/10 |

We added the three wording variations as a diagnostic after the live runs started. The [script](lookup.cjs) strips labels such as `(maxRows)`, adds short instructions or uses the entire Git-only prompt, including tool rules and the response schema. It replaces line breaks with spaces so the old CLI can read the entire prompt. For best results, give Lorebin the question and relevant code names. Leave out the instructions to the agent.

The four question rows exclude the two questions with no designated source. Both builds returned text for each original question. Check the cited passage before relying on a result. The lookup comparison measures retrieval separately from the agents' answers.

## Reproduce the report offline

Use Node.js 20 or newer from the repository root. The tests regrade the stored results and check the rendered files. Replaying the original client logs requires the private run directories.

```sh
node --test tests/benchmark/project.test.cjs
out=$(mktemp -d)
node tests/benchmark/project/report.cjs --out "$out/report"
```

To repeat the lookup comparison with a build from a full clone, replace `/path/to/previous` with a Lorebin executable built at `f3bdf13`. The fixture uses the candidate CLI built in the current checkout.

```sh
zig build
work=$(mktemp -d)
runner=tests/benchmark/project
node "$runner/fixture.cjs" "$work/base"
node "$runner/lookup.cjs" "$work/base" /path/to/previous "$work/lookup.json"
```

## Collect live results

Live runs send repository content to the configured model providers and may incur charges. Use an isolated environment with authenticated clients, Git, `tar`, `timeout` and a private work directory outside the repository.

After preparing the fixture above, use the same absolute paths in each terminal. Run one command per client.

```sh
node "$runner/run.cjs" sonnet "$work/base" "$work/sonnet"
node "$runner/run.cjs" terra "$work/base" "$work/terra"
```

The runner stops on a client error or a changed checkout. Completed trials stay in place. After both runs finish, collect and audit the results in a new directory.

```sh
node "$runner/report.cjs" --base "$work/base" --collect "$work" --out "$work/report"
```
