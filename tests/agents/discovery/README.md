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
