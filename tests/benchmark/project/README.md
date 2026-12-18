# What does Lorebin add when an agent already has Git?

Sonnet 5.5 and GPT-6.1 Terra recovered past measurements in **3 of 12 attempts with Git history, 12 of 12 with Lorebin records and no Git history, and 12 of 12 with both**. They answered the remaining 48 attempts correctly in every setup. Each model attempted the same 30 read-only tasks in three setups, with a fresh checkout for each attempt. The [results](RESULTS.md) and [chart](../../../website/assets/project.svg) cover all 180 sessions. Every session used Lorebin 0.14.0.

The records alone were enough for these questions. Adding Git history to the records did not change any answer. With records the models also needed less work on the measurement questions. With Lorebin alone they made 36 calls and used 508,476 input tokens. With Git they made 112 calls and used 2,024,998 input tokens. On the other 24 questions the token totals of the setups with records were within 8% of the Git setup for each model.

| Setup | What the agent can use |
| --- | --- |
| Git | Source, tests, docs, the local Git history of 315 commits and the built CLI |
| Lorebin | The same files in a single commit with no earlier history, plus the 137 original records, a local index and a short description of the available commands |
| Git + Lorebin | The Git checkout with its full history plus the same records, index and command description |

No setup supplies lookup results. Agents decide which tools to call. The original source includes an earlier guide for agents in all three setups. The prompt adds no other guide.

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

## How we separated history and records

The [fixture builder](fixture.cjs) uses [commit f3bdf13](https://github.com/anoopkcn/lorebin/commit/f3bdf135f9cfe85ad5ac169ea5d4309ddd838b38). It removes the root `.lorebin` directory from the entire exported history. This rewrites commit IDs and drops commits that only changed records. The two setups with Git history have the same 315 remaining commits. Documentation links, record IDs in commit subjects and explanations already in the source stay in place. Following a documentation link in the Git setup can lead to a missing file.

For the Lorebin setup the builder copies the same files into a new repository and commits them once. The builder checks that this commit has the same tree as the last commit of the full history. `git log` shows one import commit there, and `git blame` credits every line to it. The repository remains so that a proposed change can still be an unstaged diff. The prompt for this setup says that the checkout has no Git history. The agents ran no history command in its 60 sessions.

The builder checks the exported tree, refs and reachable objects and verifies that the record path has no history. It extracts the original records from the same commit separately. For the two setups with records, the [runner](run.cjs) copies the records into a fresh trial and runs `./lb sync` before the clock starts. Every setup uses the same candidate executable as `./lb`. The historical checkout contains neither these questions nor the records from the current development session.

The collector checks the prompt, Git revision, patch, staging area, untracked source files, binary and record text. It replays the client events to verify the recorded answers and tool counts. The [published data](results.json) includes the setup order, answer fields, elapsed times, tool counts, input and output tokens, client versions, Lorebin version and hashes. Raw sessions stay outside the repository.

## Interpreting calls and time

Time runs from client launch to exit. It includes model latency and tool execution. It excludes preparing the checkout, building the index, grading and any pause between trials. Creating and maintaining records also takes time, which this comparison does not measure.

The chart uses the median calls and seconds for tasks a model solved in all three setups. That set can differ by model. The report also gives all-attempt totals, timeouts and the number of questions gained and lost in each pair of setups. A client may group several commands into a single tool call. Compare a model with itself.

| Model | Client and call counter |
| --- | --- |
| Sonnet 5.5 | Claude Code with medium effort and up to 22 turns. Count tool requests. The client can deny commands outside its allowlist. |
| GPT-6.1 Terra | Codex CLI with medium effort and a read-only sandbox. Count completed tool calls, including a single call that batches commands. |

Input tokens are the client's reported total for a session and include input read from its cache. Output tokens are reported separately. The two clients send different system prompts and count tool output differently. We added the token counts after the run by replaying the stored client logs, and the runner now records them for each session. The comparison does not count the tokens spent writing the records.

The runner used a 180-second timeout per session. No session reached it. The two clients ran concurrently with at most one active session per client. A record lookup counts an explicit command or record path in a tool request. A request can fail, and indirect access can go undetected. A change in the answer need not come from a lookup.

Agents tried a record lookup in 24 of 60 sessions with Lorebin alone and 26 of 60 with Git and Lorebin. All 24 sessions on measurement questions with records included one. The other questions could be answered from the source, so a score of 60 with Lorebin alone does not mean the records replaced the code.

## Limits of this comparison

This is a development benchmark on one repository. We used the questions to inspect ranking while working on retrieval. The 180 sessions cover 30 distinct tasks, and each task ran once per model and setup. Changes in latency, caching and model behavior can affect individual pairs.

The records were written by people and agents who had the Git history. The Lorebin setup shows what the records and the current files preserve. It does not show what a project would record without version control.

The first session of each client ran alone to check client access and is part of the data. We stopped the Terra run after three sessions to move it to another terminal. The session in progress was discarded and repeated.

An [earlier run](https://github.com/anoopkcn/lorebin/blob/70048074e0f400d0d45968606dfde14101fab273/tests/benchmark/project/RESULTS.md) used a build from before 0.14.0 and older client versions. It had no setup without Git history. Its third setup added a guide excerpt to the prompt. The models passed 53 of 60 attempts with Git and 60 of 60 with Git and Lorebin, and recovered measurements in 5 of 12 attempts with Git. The guide led to more lookups and the same score.

All timed sessions used the build identified by `fixture.version` and `fixture.binary` in the data. The data also records the hash of the runner. The scorer accepts that hash or the hash of the current runner.

## Check retrieval without running an agent

The [lookup comparison](lookup.json) runs four wordings of each problem through `recall --brief` and the ten patches through `review --diff`. The reference build is the CLI from `f3bdf13`. The new build includes fixes made before 0.14.0. Lorebin 0.14.0 returned the same record IDs as the new build for every lookup in the table. For each task, we checked for any designated source ID in the results. A matching record might cover only part of the task. A different record might also be useful.

| Lookup | First before | First after | First three before | First three after |
| --- | ---: | ---: | ---: | ---: |
| Full question | 21/28 | 26/28 | 24/28 | 27/28 |
| Question without answer field names | 21/28 | 26/28 | 24/28 | 27/28 |
| Question with review and formatting instructions | 17/28 | 26/28 | 18/28 | 27/28 |
| Whole agent prompt | 4/28 | 10/28 | 9/28 | 17/28 |
| Proposed diff | 3/10 | 5/10 | 7/10 | 8/10 |

We added the three wording variations as a diagnostic during the earlier run. The [script](lookup.cjs) strips labels such as `(maxRows)`, adds short instructions or uses the entire Git-only prompt, including tool rules and the response schema. It replaces line breaks with spaces so the old CLI can read the entire prompt. For best results, give Lorebin the question and relevant code names. Leave out the instructions to the agent.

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
