# Does Lorebin help when the agent already has Git?

Agents passed **6 of 12 attempts with Git alone and 8 of 12 with Git and Lorebin**. We gave three agents two investigations and two code changes from Lorebin's own development history. Each agent tried each task once per setup in a fresh checkout.

The clearest example was a SQLite query review. Blablador found the original explanation of the query plan, opened the full record and answered correctly in 45 seconds with 15 tool calls. The Git-only attempt reached the 180-second limit after 30 calls. On a separate audit, Blablador got the right answer both ways and took 114 seconds with Lorebin and 97 seconds with Git alone.

Both extra passes in the overall score came from Sonnet's code changes. Neither session explicitly looked up records. In the Git-only sessions, the reporting test paired the wrong inputs and the recall fix changed ordinary search. Both failures disappeared in the other runs. One pair per task cannot establish why the outcomes changed. Terra passed the same three tasks in both setups and used more calls and took longer on those three with Lorebin.

See the [chart](../../../website/assets/history.svg), [results by task](RESULTS.md) and [session data](results.json).

## What the agents saw

The [fixture builder](fixture.cjs) reconstructs three historical checkouts. It exports the Git history up to each revision, excluding the root `.lorebin/` directory all the way back. This prevents a Git search from recovering the withheld records. Filtering changes commit IDs and drops commits that only changed records. Both setups keep the same remaining Git history, commit messages, code, tests, documentation, benchmark data and version of the compiled CLI. The guide in `skills/lorebin/SKILL.md` is part of the source tree in both.

For each revision, the builder compares the filtered tree with the original files, checks reachable objects and refs, and confirms that the record path has no Git history. It extracts the actual records from that revision separately. In the Lorebin setup only, the [runner](run.cjs) restores them, supplies a copy of the historical executable as `./lb` and builds the local index. It adds one paragraph explaining where the guide is and how to search. Each agent chooses whether to consult the records. The prompt includes no lookup results.

| Task | Original revision | Filtered commits | Records available with Lorebin | Evidence that already existed |
| --- | --- | ---: | ---: | --- |
| Tag filter | [a92ffb5](https://github.com/anoopkcn/lorebin/commit/a92ffb50ff1c44c09c2bf5bba9f13b7a878e5484) | 294 | 119 | [SQLite query plan](https://github.com/anoopkcn/lorebin/blob/a92ffb50ff1c44c09c2bf5bba9f13b7a878e5484/.lorebin/records/c8jpvx35wx5f/RECORD.md) |
| Reader audit | [a6e55a5](https://github.com/anoopkcn/lorebin/commit/a6e55a5afb5eacfa7ec0e0ab35f00d7d8d1a2e81) | 306 | 134 | [Search quality](https://github.com/anoopkcn/lorebin/blob/a6e55a5afb5eacfa7ec0e0ab35f00d7d8d1a2e81/.lorebin/records/3j3h5cdszcn7/RECORD.md) and [reader scores](https://github.com/anoopkcn/lorebin/blob/a6e55a5afb5eacfa7ec0e0ab35f00d7d8d1a2e81/.lorebin/records/z5q68gdxxg08/RECORD.md) |
| Report change and recall fix | [ee8e7e3](https://github.com/anoopkcn/lorebin/commit/ee8e7e30c4bd73e91a00c3951f03ac28bbbd61a4) | 301 | 127 | [Seven unrelated searches returned 13 notes](https://github.com/anoopkcn/lorebin/blob/ee8e7e30c4bd73e91a00c3951f03ac28bbbd61a4/.lorebin/records/3g4v01bv4r4v/RECORD.md) |

We wrote the [task prompts](fixture.cjs) for this comparison. Both investigation answers can be recovered from the project without the records. Both code changes start from the same commit, before the later recall fix. Its observation describes the problem. The task prompt specifies the desired behavior in both setups. The historical checkouts exclude subsequent solutions, the evaluation code and any records written for this study.

## What counts as a pass?

The agent must finish before the deadline. An investigation gets credit for one exact JSON object containing all requested values, even if the answer includes surrounding prose. Unknowns, extra fields or changes to the checkout fail.

| Task | What the grader checks |
| --- | --- |
| Tag filter | The agent must identify the thresholds of 128 hits and 2,048 tag rows, explain the effect of unary plus by selecting the correct flag and rule out the shortcut for file queries. |
| Reader audit | The agent must recover all five requested figures from the checked-in comparison of two builds. |
| Report change | The summary and rendered table must count unrelated searches with hits separately from individual notes and partial histories. The independent checks use 0, 3 and 16 searches with hits and two notes per hit. |
| Recall fix | Longer questions must match enough distinct stems across candidates before the result limit applies. The checks cover repeated stems, short queries, record IDs, file lookups, ordinary search and a populated project with no useful match. |

The [verifier](verify.cjs) works in a clean copy. It first runs the original targeted suite, then checks that the agent's regression tests fail on the original code and pass on the patch. It also runs the original suite against the patch and applies [independent checks](checks.cjs) that the agents never saw. All checks must pass. The original reporting test compares an entire object, so the verifier adds the required `nonempty:16` field to that one expectation when testing the new implementation. The Zig suite stays unchanged.

We also tested patches left on disk at the deadline. The report flags any that passed the checks. The score still counts those sessions as timeouts. For example, Blablador's reporting change passed with both setups, but only the Git session finished in time.

## How to read the numbers

- The chart counts passes across all four tasks. The efficiency columns total only the tasks each model passed with both setups. The report also includes every attempt and each timeout.
- Elapsed time runs from client launch to exit, including model latency, tools, builds and tests the agent runs. It excludes fixture setup, initial indexing, independent verification and pauses between sessions. The experiment does not measure the effort to create the records.
- The tool count includes Claude Code tool requests, completed Codex tool calls or Pi tool starts. A shell call can issue multiple commands. The Git and memory columns track explicit attempts and can miss indirect access.
- Each task has one pair per model. The first setup alternates by task and model. The clients ran concurrently, with one active session per client. Network latency, caching, shared machine load and model variability can change the results. The sample comes from one project and includes two tasks about its own benchmark.
- Claude Code ran with a command allowlist and denied some compound commands in both setups. The session data includes those counts. The agents had different tool interfaces and permissions. Compare results within a client.

| Model | Client | Settings |
| --- | --- | --- |
| Sonnet 5.5 | Claude Code 2.1.346 | Medium effort and 22 turns for investigations or 40 for changes |
| GPT-6.1 Terra | Codex CLI 0.178.0 | Medium effort with read-only investigations and workspace writes for changes |
| Blablador `alias-large` | Pi 1.10.0 | Fresh Pi configuration and a 20-second pause between sessions |

The time limits were 180 seconds for investigations and 420 seconds for code changes. The model alias can change. The historical builds reported Lorebin 0.12.0. We used Zig 0.17.1, Node.js 26.13.1 and Git 2.56.0.

## Collection notes

The initial runner gave Pi a private home and temporary directory, but its shell could still write elsewhere. Pi used fixed paths under `/tmp` for scratch work. We interrupted the last session just after launch, before it produced a result. We restarted that session in a fresh checkout with the same prompt and deadline and restricted filesystem writes to its trial directory. The interruption did not replace a scored attempt.

This affects the Git side of Blablador's recall fix. The restriction blocked two attempts to write outside the trial. Its row records the new runner hash and `sandbox-exec` setting. The other rows use the runner hash in each client's manifest. Both attempts timed out without the required regression test. The results include a second comparison that omits this pair. New runs apply the [write restrictions](isolate.cjs) to every Pi session.

## Rebuild the report offline

Run these commands from the repository root with Node.js 20 or newer. The public JSON stores timings, call counts and verification outcomes. For the reader audit, the report compares the hash of the complete answer with the hash of the expected answer after sorting the field names. The report recalculates the scores from these fields. Running the tests on the submitted patches again requires the private checkouts.

```sh
node --test tests/benchmark/history.test.cjs
out=$(mktemp -d)
node tests/benchmark/history/report.cjs --out "$out/report"
```

## Run new sessions

Live runs send repository content to the configured model providers and can incur charges. Use an isolated environment with a full Git clone, the project toolchain, Node.js, `jq`, `tar`, `timeout` and authenticated clients. Pi needs `sandbox-exec` on macOS or `bwrap` on Linux. It reads `BLABLADOR_API_TOKEN` or `BLABLADOR_API_KEY`. The clients can run shell commands. Keep the work directory private and outside the repository.

```sh
zig build
work=$(mktemp -d)
runner=tests/benchmark/history
node "$runner/fixture.cjs" "$work/base"
node "$runner/run.cjs" sonnet "$work/base" "$work/sonnet"
node "$runner/run.cjs" terra "$work/base" "$work/terra"
node "$runner/run.cjs" blablador "$work/base" "$work/blablador"
```

To match the collection schedule, start the three client commands concurrently in separate terminals with the same absolute work path. The first four sessions per model investigate the two questions. Inspect `changes.diff`, `result.json` and any untracked files for sessions 5 through 8 before executing the submitted code. After review, verify the patches and collect the results.

```sh
node "$runner/verify.cjs" "$work/base" "$work"/*/[5-8]
node "$runner/report.cjs" --collect "$work" --out "$work/report"
```

The report directory contains the two SVGs, the score tables and the session data. Keep transcripts, credentials, raw patches and project copies out of Git.
