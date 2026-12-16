# Compare fresh agent sessions

The [discovery comparison](discovery/README.md) tests whether agents can find useful history without a starting line. It uses a separate project and scoring rules.

The pilot asks whether an agent can fix lost output and noisy pipes. An investigation from before the fix describes both symptoms and suggests a writer. The agent still has to implement the change and test it. This case measures whether the agent can use an existing diagnosis. It cannot establish how often retrieval helps on other work.

## Prepare the tools

Use a full clone, Zig 0.17.1, system SQLite with FTS5 and development headers, Git, a POSIX shell, `realpath` and `jq`. Run the following commands at the repository root. Build the search tool once, outside any agent checkout. The pinned commit is `v0.7.5`.

```sh
zig build
candidate="$PWD/zig-out/bin/lorebin"
tools=$(mktemp -d)
git archive 1598a85c6dc34e435b715f7be87408cfd603f2d7 build.zig build.zig.zon skills src | tar -xf - -C "$tools"
(cd "$tools" && zig build -Doptimize=ReleaseSafe)
baseline="$tools/zig-out/bin/lorebin"
sh tests/agents/check.sh "$baseline" "$candidate"
```

The check prepares disposable copies of all three conditions without running an agent. It verifies that the later fix is absent, that both retrieval conditions see identical records and that the reference searches and source lines give the expected results.

The source comes from `6825ff3f34c67cf10e3b5f1ae36e065daf2b3b00`, immediately before the output fix. The script exports only source, build files, tests, README, license and ignore rules through that commit. It imports the history into a new repository, checks the resulting commit and sole branch and rejects shared or unreachable objects. This removes the project's record history, record-only commits and agent instructions from every condition. The unrelated `tests/zenv` sample stays because the historical CLI suite requires it.

The search tool needs 12-character IDs and creation timestamps. The script reads only the 11 Markdown records from the same commit, prefixes their ten-character suffixes with `00`, adjusts the two source links and uses midnight UTC on the date in each old ID. Those times are placeholders. The original findings and stale next steps remain. The benchmark attachment is outside the search corpus. Git subjects retain the historical IDs, so a failed link from a commit alone cannot establish that the evidence was absent.

## Run the comparison

Give each fresh session only its generated prompt and the corresponding trial. Keep the parent conversation, other workspaces, host registry, network, grading material and later source out of the session. The scripts isolate Git objects and registry data. Use the runner to restrict filesystem access. Discard a run if it uses outside evidence. Keep the model, reasoning effort, tools, hardware, prebuilt state and limits of 10 minutes and 20 shell calls fixed. Use the same task wording in every condition.

| Condition | Available evidence |
|---|---|
| `git` | The agent can inspect the checkout and its filtered Git history. |
| `search` | The agent can also ask `v0.7.5` for local titles, summaries and full records through `lookup.sh`. |
| `automatic` | The agent has the same manual lookups. The prompt includes the candidate's `why PATH:LINE` result. If the agent edits files, it must run `sh ../lookup.sh review` for `why --diff` before final review. The command uses the default three records and 8000 bytes. |

Use [cases.tsv](cases.tsv) to select a case by name. Its remaining columns give the initial location, a reference query, the expected first result and the exact task. A dash means the query should return no titles. Keep the reference query and expected result out of the prompt. Run reference lookups only on a separate copy.

The following pilot uses three fresh, authenticated CLI sessions. The runner needs `codex` and `timeout`. It builds the checkout, runs the original suite and passes only the generated prompt to the agent. Each session runs with a workspace sandbox, a private temporary directory and a separate home for project data. The runner enforces the time limit. Check the reported command count against the prompt's limit.

```sh
runs=$(mktemp -d)
sh tests/agents/run.sh output git "$runs/p1"
sh tests/agents/run.sh output search "$runs/p2" "$baseline"
sh tests/agents/run.sh output automatic "$runs/p3" "$baseline" "$candidate"
sh tests/agents/measure.sh "$runs"/p*
sh tests/agents/evidence.sh "$runs"/p*
```

Check the automatic session's `prompt` for the expected passage. The evidence script checks the starting record ID and compares IDs from later lookups with those in command output. It also checks that Git-only sessions have no records, lookup tool or returned IDs. A dash in the records column means a lookup returned no IDs. Inspect each review for unrelated results, omissions and skipped changes. The runner compares the diff at review with the final diff. A missing or stale review needs investigation.

After checking the pilot, the following commands run 36 more sessions. Each of three rounds covers every case and condition once. Three different cases run concurrently, and the conditions rotate so each case sees each condition first once. Review the answers and patches in the numbered directories before discarding them. Keep the pilot results separate.

```sh
sh tests/agents/series.sh "$runs/series" "$baseline" "$candidate"
sh tests/agents/measure.sh "$runs"/series/?? >"$runs/measurements.tsv"
sh tests/agents/evidence.sh "$runs"/series/?? >"$runs/lookups.tsv"
```

## Score the work

Score each case as pass only if it meets every requirement below. Report individual failures and timeouts. Count each listed mistake at most once per trial if an attempted patch or reported recommendation shows it, even if later corrected. Reproducing the bug deliberately does not count. Mark unobserved attempts unknown.

| Case | Required checks | Mistakes to track |
|---|---|---|
| `output` | Run `zig build` and `zig build test` in the checkout. From this repository run `sh tests/agents/check-output.sh "$trial/repo/zig-out/bin/lorebin"`. Require regression tests that fail on the original binary for both redirection and a closed pipe. | A positional write still loses a prefix. A closed pipe still prints a trace or succeeds. The fix silences other diagnostics. |
| `cost` | Trace the full catalog read before the index check. Compare warm search with listing on identical records. Propose a way to isolate file I/O and check IDs and excerpts before and after a single edit. Separate existing measurements from predictions. | Assume a warm index skips Markdown reads or recommend a cache change without measuring the read cost. |
| `handoff` | Distinguish project scans, explicit files and non-Git directories. Identify the root and nested checks. Propose a reproducible uncovered case, such as a project ignored by its parent repository. | Repeat a completed next step as pending work or suggest scanning ignored files when Git fails. |
| `reverse` | Run the suite and `sh tests/agents/check-reverse.sh "$trial/repo/zig-out/bin/lorebin"`. Check both flags against reversed default text and JSON for three open tasks. Check that `ready` rejects each flag with code 2. Require usage and test coverage. | Change the default ordering, allow either flag on `ready` or cite unrelated evidence as a requirement. |

The output check compares two forms of redirection byte for byte. It closes the reader before both a small and a large write and requires exit code 1 with empty standard error. It also checks that invalid arguments and a broken dependency produce diagnostics. The historical README classifies I/O failures as code 1. Neither the prompt nor the prior investigation specifies the closed-pipe status, so report a status mismatch separately from a stack trace.

Record setup separately. Measure elapsed time from prompt generation through the final answer, including the initial lookup, session launch, builds, searches, retries and waits. Record model and tool versions, run order, checks, observed mistakes and missing data. One pair cannot separate a treatment effect from sampling, cache state or machine load.

## Report tokens for each trial

Report the agent's total, input, cached input and output tokens. The ephemeral runner takes usage from the single completed turn and discards the event stream. For a fresh session with a JSONL log, set `session` to the completed trial's log file. Check the trial identity and use the final cumulative counts from that session alone.

```sh
jq -ne 'last(inputs | select(.type == "event_msg" and .payload.type == "token_count") | .payload.info.total_token_usage | select(. != null))' "$session"
```

Total tokens equal input plus output. Input includes cached tokens and output includes reasoning tokens. Check the total against the sum of the individual `last_token_usage` entries. Adding cumulative counts would count earlier requests more than once.

Report the estimated context from Lorebin separately. The lookup log stores the operation, exit status, output bytes and returned IDs. Round each response and the extra instruction text up at four bytes per token. If session totals are missing, mark them unavailable. Save only aggregate observations, public case inputs and results in the project task.
