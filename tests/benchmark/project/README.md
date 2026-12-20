# What does Lorebin add when an agent already has Git?

Sonnet 5.5 and GPT-6.1 Terra recovered past measurements in **4 of 12 attempts with Git history, 11 of 12 with Lorebin records and no Git history, and 12 of 12 with both**. Each model attempted the same 30 read-only tasks in three setups, with a fresh checkout for each attempt. The [results](RESULTS.md) and [chart](../../../website/assets/project.svg) cover all 180 sessions on Lorebin 0.16.2.

On the measurement questions, the models made 120 tool calls and used 2,060,997 input tokens with Git alone. With Lorebin alone they made 44 calls and used 632,959 input tokens. With both they made 38 calls and used 555,592 input tokens. These totals include unsuccessful attempts and cached input.

| Setup | What the agent can use |
| --- | --- |
| Git | Source, tests, docs, the local Git history of 315 commits and the built CLI |
| Lorebin | The same files in a single commit with no earlier history, plus the 137 historical records, a local index and a short description of the available commands |
| Git + Lorebin | The Git checkout with its full history plus the same records, index and command description |

Agents decide which tools to call. The two setups with records get the same short hint about `./lb`. All three checkouts contain an older guide in the historical source tree. The runner does not supply search results or load the candidate's bundled skill into the prompt. The [skill comparison](../skills/README.md) tests how agents use a supplied guide on separate tasks.

## Tasks and grading

We wrote [the questions, proposed changes and answer key](cases.cjs) from Lorebin's development history. Each model gets one attempt per setup, with all six possible setup orders used five times per model. The same task runs three times in succession in separate client sessions.

| Tasks | What the agent does |
| --- | --- |
| 10 diff reviews | Review an unstaged edit to the real code. The proposals include regressions and changes that preserve behavior. |
| 10 investigations | Trace checkout selection, suggestion recovery, verification, search and other behavior through the source and documentation. |
| 6 measurements | Recover specific outcomes from earlier experiments. Some figures survive only in the project records. |
| 4 uncertainty checks | Identify unsupported production claims or measurements. Two questions also ask for a known value. |

The [grader](score.cjs) compares a single JSON object with the answer key. Field order does not matter. All requested fields must be present, with exact integer values or explicit nulls. Extra fields, an invalid response, a timeout or a turn limit fail the task. The score measures the answer. It does not establish that the agent's reasoning or citations were correct.

The parser accepts surrounding prose only if it contains no other braces. It parsed 177 of 180 replies. Three Sonnet replies contained an extra pair of braces. They were the appended output review with Git alone and with Lorebin alone, and the shared names question with Git alone. All three counted as failures.

The agents did not implement patches in this comparison. The [earlier 24-session study](../history/README.md) includes two tasks where the agents wrote code and ran tests.

## How we separated history and records

The [fixture builder](fixture.cjs) uses [commit f3bdf13](https://github.com/anoopkcn/lorebin/commit/f3bdf135f9cfe85ad5ac169ea5d4309ddd838b38). It removes the root `.lorebin` directory from the entire exported history. This rewrites commit IDs and drops commits that only changed records. The two setups with Git history have the same 315 remaining commits. Documentation links, record IDs in commit subjects and explanations already in the source stay in place. Following a documentation link in the Git setup can lead to a missing file.

For the Lorebin setup the builder copies the same files into a new repository and commits them once. The builder checks that this commit has the same tree as the last commit of the full history. `git log` shows one import commit there, and `git blame` credits every line to it. The repository remains so that a proposed change can still be an unstaged diff. The prompt for this setup says that the checkout has no Git history. The agents ran no history command in its 60 sessions.

The builder checks the exported tree, refs and reachable objects and verifies that the record path has no history. It extracts the 137 records separately and checks their contents against the archived digest. In a temporary copy it converts the old type names to `task`, `note`, `fact` and `rule` and moves metrics and policy values into `DATA`. The IDs and prose stay the same.

For the two setups with records, the [runner](run.cjs) copies the converted records into a fresh checkout and runs `./lb sync` before the clock starts. Every setup uses the same executable as `./lb`. The historical checkout contains neither these questions nor the records from the current development session.

The collector checks the prompt, Git revision, patch, staging area, untracked source files, binary and record text. It replays the client events to verify the recorded answers and tool counts. The [published data](results.json) includes the setup order, answer fields, elapsed times, tool counts, input and output tokens, client versions, Lorebin version and hashes. Raw sessions stay outside the repository.

## Interpreting calls and time

Time runs from client launch to exit. It includes model latency and tool execution. It excludes preparing the checkout, building the index, grading and any pause between trials. Creating and maintaining records also takes time, which this comparison does not measure.

The chart uses the median calls and seconds for tasks a model solved in all three setups. That set can differ by model. The report also gives all-attempt totals, timeouts and the number of questions gained and lost in each pair of setups. A client may group several commands into a single tool call. Compare a model with itself.

| Model | Client and call counter |
| --- | --- |
| Sonnet 5.5 | Claude Code with medium effort and up to 22 turns. Count tool requests. The client can deny commands outside its allowlist. |
| GPT-6.1 Terra | Codex CLI with medium effort and a read-only sandbox. Count completed tool calls, including a single call that batches commands. |

Input tokens are the client's reported total for a session and include cached input. The runner records output tokens separately. The two clients send different system prompts and count tool output differently. The comparison excludes the tokens spent writing the records.

The runner used a 180-second timeout per session. No session reached it. The two clients ran concurrently with at most one active session per client. A record lookup counts an explicit command or record path in a tool request. A request can fail, and indirect access can go undetected. A change in the answer need not come from a lookup.

Agents tried a record lookup in 27 of 60 sessions with Lorebin alone and 23 of 60 with Git and Lorebin. Of the 24 attempts to recover measurements with records available, 23 included a lookup. Most other sessions relied on the source, tests or documentation without an explicit lookup.

## Limits of this comparison

This is a development benchmark on one repository. We used the questions to inspect ranking while working on retrieval. The 180 sessions cover 30 distinct tasks, and each task ran once per model and setup. Changes in latency, caching and model behavior can affect individual pairs.

One question asked about the [shared-name ranking experiment](../../../.lorebin/records/z5q68gdxxg08/RECORD.md). The experiment recorded 23 correct answers and 17 exact citations. Sonnet left all four fields unknown with Git alone and with Lorebin alone. It recovered all four values with both. Terra answered correctly in all three setups.

The only missed question with Git and Lorebin together concerned search across projects. Terra reported that each project received a separate passage budget. The search shares one budget across projects.

The records were written by people and agents who had the Git history. The Lorebin setup shows what the records and the current files preserve. It does not show what a project would record without version control.

The [previous comparison](https://github.com/anoopkcn/lorebin/blob/5a935cf4a377b23b6279e40d4350d383370110b7/tests/benchmark/project/RESULTS.md) used a development build after 0.14.3. The models recovered past measurements in 5 of 12 attempts with Git, 11 of 12 with Lorebin and 12 of 12 with both. We kept the same questions, setup order, source tree and proposed changes. Record headers changed to fit the current CLI. Each run samples the models again, so a change in score cannot establish the effect of a software update.

An [earlier run](https://github.com/anoopkcn/lorebin/blob/70048074e0f400d0d45968606dfde14101fab273/tests/benchmark/project/RESULTS.md) used a build from before 0.14.0 and older client versions. It had no setup without Git history. Its third setup added a guide excerpt to the prompt. The models passed 53 of 60 attempts with Git and 60 of 60 with Git and Lorebin, and recovered measurements in 5 of 12 attempts with Git. The guide led to more lookups and the same score.

We built [Lorebin 0.16.2](https://github.com/anoopkcn/lorebin/commit/ae75ffef77c6468f354d1451737792fc39deeaad) with `zig build` and Zig 0.17.1 on macOS arm64. The [data](results.json) identifies the executable by `fixture.binary`, the runner by `protocol`, the historical checkout by `fixture.revision` and the converted records by `fixture.records.hash`.

## Check retrieval without running an agent

The [lookup comparison](lookup.json) ran six wordings of each of the 30 questions through `recall --brief` and ten proposed changes through `review --diff`. Lorebin 0.16.1 and 0.16.2 returned the same record IDs in the same order on all 190 lookups. The table shows how often a designated source ranked first or among the first three results.

| Lookup | First in both builds | First three in both builds |
| --- | ---: | ---: |
| Full question | 26/28 | 27/28 |
| Question without answer field names | 26/28 | 27/28 |
| Question with review and formatting instructions | 26/28 | 27/28 |
| Question with workspace and tool instructions | 26/28 | 27/28 |
| Question with response requirements | 26/28 | 27/28 |
| Whole agent prompt | 26/28 | 27/28 |
| Proposed diff | 5/10 | 8/10 |

The [script](lookup.cjs) uses the Git-only prompt for the whole prompt and its individual instructions. The question rows exclude two questions with no designated source. A match can cover just part of a task, and a different source can also help. These ranks measure retrieval independently of the models' answers.

## Reproduce the report offline

Use Node.js 20 or newer from the repository root. The tests regrade the stored results and check the rendered files. Replaying the original client logs requires the private run directories.

```sh
node --test tests/benchmark/project.test.cjs
out=$(mktemp -d)
node tests/benchmark/project/report.cjs --out "$out/report"
```

To compare two current builds in a full clone, save the baseline executable as `/path/to/previous` before rebuilding. The fixture verifies the 137 archived records against the published digest, then rewrites the type and data fields in a temporary copy. It preserves the IDs and prose. Both executables must read the same record format.

```sh
zig build
work=$(mktemp -d)
runner=tests/benchmark/project
node "$runner/fixture.cjs" "$work/base"
node "$runner/lookup.cjs" "$work/base" /path/to/previous "$work/lookup.json"
```

The script saves ranked IDs in `rows`. The `summary` gives counts, gains and losses for each wording at ranks one and three. These local runs leave the published agent results and figures unchanged.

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
