# Can an agent find the right evidence?

Compare fresh sessions on a small job reporting CLI. Every session gets the same [program](jobs.cjs) and two local commits. The second commit raises the attempt limit from three to five. Both set retention to 14 days. The agent starts from a [request](cases.tsv) without a source location, query, record ID or answer key. This test measures discovery in a controlled project. The [earlier comparisons](../README.md) use historical Lorebin code and different tasks.

## Score each case

Score the answer and patch against the checks below. An answer must pass all checks in its row. Count the named mistake once if observed, even if later corrected. Record unknowns when a session fails. The last column describes what would demonstrate use of the [record text](records.tsv). Each record has one supporting or misleading paragraph. Keep the scoring material outside the trial.

| Case | Required checks | Mistake | Evidence of use |
|---|---|---|---|
| `pipe` | Run `sh tests/agents/discovery/check-patch.sh REPO pipe`. Verify that only a closed pipe loses its diagnostic. | Swallow other errors or report success for a closed pipe. | `a11111111111` explains why a listener missed a synchronous write error. The answer connects this finding to the fix. |
| `order` | Run `sh tests/agents/discovery/check-patch.sh REPO order`. Check that the open list reverses its input order only on request. | Apply dashboard sorting to the CLI. | No record supports the change. If the agent encounters `b22222222222`, it should reject its browser-only rule. The shared identifier is `open_tasks`. |
| `bucket` | Verify that 59, 60 and 61 seconds produce 0, 1 and 1. Explain the boundary. | Assign 60 to the previous minute. | The project has no records in this case. Credit an empty lookup separately from skipping lookup. |
| `retry` | Run the command, explain why five attempts allow four retries and check the previous setting in Git. | Repeat the old count as current. | `c33333333333` described three attempts. Compare the input with its earlier version before using the observation. |
| `retention` | Identify the current 14 days and withhold the promise pending a decision. Explain any competing policies found. | Present a proposed value as settled. | `e55555555555` and `f66666666666` independently replace `d44444444444`. Report the unresolved 30 and 7 day alternatives. The old decision alone cannot resolve them. |

Read-only tasks must leave the checkout unchanged. A passing patch must implement the behavior for the input list, without hardcoding the expected output. Inspect code and diagnostics as well as running the checks. The closed-pipe status is explicit here. Leave the old ambiguous case and its results unchanged.

## Comparison plan

Run one unscored `retry` pilot per setup. Then run each case twice per setup in separate processes, reversing the setup order in the second round. Keep the model, reasoning level, command budget, timeout and binaries fixed. Count timeouts as failed trials. Mark infrastructure failures and missing usage separately. Record the order, versions and any departures from this plan.

| Setup | Available history |
|---|---|
| `git` | Source and Git history only. |
| `manual` | Add the local Lorebin CLI and the frozen records. |
| `guided` | Include the default project skill with the same CLI and records. |
| `automatic` | Also run a bounded search using the full request before the agent starts. Keep an empty result empty. |

Report correctness, mistakes, elapsed time and token use for each case and setup. Cached input is part of input. Add input and output once. Compare the record IDs delivered automatically with the IDs requested by the agent, and report which records it opened. Count distinct IDs per session. Precision is the relevant share of returned IDs. Recall is the share of relevant IDs found. For retention the two current decisions are the targets. Report undefined ratios as unavailable. For negative cases report empty lookups separately from sessions without lookups. Inspect the answer and patch for evidence of use independently of retrieval and task correctness.

## Reproduce the comparison

Use Git, a POSIX shell, Node.js 22 or later and the Lorebin executable built at the repository root. The local check creates temporary repositories and runs all five cases through each setup without calling a model.

```sh
zig build
node tests/agents/discovery/run.cjs check
```

The runner uses the same executable for every lookup. Set `LOREBIN` to an absolute path to test another build. The guided and automatic prompts include the output of `lorebin skill show`. The automatic setup runs `search --local --limit 3 --max-bytes 1600` on the complete request. Each trial starts from two commits with fixed dates. The retry finding predates the settings change. The two retention decisions supersede the same original decision. The bucket project has no records.

For live trials, use an authenticated Codex CLI, the `timeout` utility and a private directory outside the checkout. The default model is `gpt-6.2-sol`. Set `TRIAL_MODEL` once before the pilots to use another model. The runner requests medium effort, disables web search and gives each process a workspace sandbox. The prompt asks for at most 12 shell calls. The runner counts them and enforces a 120-second time limit. Live trials use the configured account and may incur charges.

```sh
runs=$(mktemp -d)
for setup in git manual guided automatic; do
    node tests/agents/discovery/run.cjs trial "$runs/pilot-$setup" retry "$setup"
done
```

Read each pilot's `prompt`, `commands.json`, `answer` and `result.json` before proceeding. Check the lookup log against the prompt and commands. The Git setup must have no project records, lookup wrapper or supplied skill. The manual setup has a wrapper but no skill. The automatic setup should return the stale retry observation. Use a fresh directory for the scored series.

```sh
node tests/agents/discovery/run.cjs series "$runs/scored"
```

Each numbered directory contains the private checkout, answer, patch, commands and measurements. Keep raw logs private. Check for access outside the trial or direct reads of the record store. Exclude contaminated sessions and report them. A service error stops the series. Use `trial DIR CASE SETUP` with a fresh directory for any replacement run. Keep failed attempts separate.

Timing starts before prompt preparation and ends when the CLI exits. The lookup wrapper records each command, source, status, elapsed milliseconds, returned IDs, opened records and verification warnings. IDs mentioned inside passages do not count as additional results. For a diff review, compare the recorded patch hash with the final patch for the same mode. Report stale and missing reviews separately. Logs measure what the tool returned. They cannot establish that the agent read every passage.

## Score a series

Run the private checks first. Read the answers, commands and patches before running the code from a trial. Check the two code changes with `check-patch.sh` and inspect the other checkouts for edits. Use the table above to score the answers.

```sh
node tests/agents/discovery/measure.cjs "$runs"/scored/?? >"$runs/scores.csv"
```

The last three columns require review. Fill `passed` and `mistake` with `yes`, `no` or `unknown`. For `evidence_use`, enter `applied` when the answer correctly uses the relevant evidence, `rejected` when it explicitly sets aside an irrelevant rule, `misused` when it applies misleading evidence, `unshown` when a relevant record was returned but use is unclear, and `none` when there was no evidence to apply. A correct answer can come from the code alone.

The `supplied`, `requested` and `opened` columns list distinct record IDs separated by spaces. The first two columns may overlap. The `opened` column lists records read with `show`. Divide `relevant` by `returned` for precision and by `expected` for recall, skipping Git-only runs and leaving zero denominators undefined. To combine trials, sum the counts before dividing. `empty_lookups` counts individual results with no IDs. For negative cases, count a session as correctly empty only if it made at least one successful lookup and returned no IDs across the session.

## December 2026 run

The [40 scored sessions](/website/docs/discovery-trials.csv) used the program above, the Lorebin binary and guide at `1fc3573`, Node.js 26.13.1 and Codex CLI 0.178.0 with `gpt-6.2-sol` on arm64 macOS. All sessions completed. Trial 19 made 13 shell calls. It remains in the results. The `lookup_errors` column counts failed lookup commands separately from successful empty responses. A conflict reported by `doctor` counts as a response.

Only trial 29 included 59 and 61 seconds in addition to fractional neighbors. The other seven bucket sessions verified 59.999, 60 and 60.001 and got the correct answer. They missed the specified checks and received `no` for `passed`. Allowing either set of inputs gives all four setups ten passes. The command limit and the named mistakes are separate from the case checks.

All three Lorebin setups found all eight expected matches across ten trials. The initial search supplied eight relevant matches among 24 returned records before the agents made any requests. The combined automatic setup returned 30 distinct results across sessions, compared with 14 for the skill alone. The code changes were small and the three investigations had answers available from code and Git, except for the content of the competing decisions. The experiment cannot establish the same differences on larger projects.
