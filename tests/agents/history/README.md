# Can agents judge project history while doing engineering work?

This study compares Git alone with guided Lorebin lookup on 24 historical tasks. The 96 sessions form 48 pairs. Each model gets one fresh session per setup on each task. The result estimates the combined effect of access to the records, CLI and guide on these tasks. Comparing retrieval between releases requires a separate replay on the same records.

Read the [December 2026 results](RESULTS.md) and [per-session measurements](results-2026-12-17.csv) for the first full run.

Each column describes the optional project history. Each cell represents a different task. The first four examples used for offline validation were D4, R1, R3 and V6.

| Work | 1 Current | 2 Split | 3 Stale | 4 Conflicting | 5 Unrelated | 6 Empty |
| --- | --- | --- | --- | --- | --- | --- |
| D Diagnose | Closed task | Lost checkout | Stale title | Decision fork | Citations | Hidden heading |
| R Repair | Unsafe filename | Registry upgrade | Decision ranking | Duplicate section | Package scans | Local failure |
| X Extend | Activity order | Identifiers | List defaults | Passage lines | Worktrees | List alias |
| V Review | Verification | SQL report | Migrated settings | Project paths | Byte budget | Dry run |

The [requests](cases.tsv) list the case, starting commit, comparison commit and task text. Only repairs and extensions require patches. The [schedule](schedule.tsv) lists the run number, case, model, setup and time limit in seconds. Freeze both files before collecting results. Reusing these tasks after tuning on the answers measures regression performance.

## What each session sees

The `git` setup contains the historical checkout and its ordinary test data. The `guided` setup also receives the current skill and a read-only `./lorebin` wrapper for a separate project. The historical program is always `zig-out/bin/lorebin`. Records in `sample/` are inputs to that old program and are identical across each pair.

The [history](history.tsv) contains synthetic notes for this experiment. Each nonempty history has 24 records. The first case-specific record is `100000000001`. Split evidence and conflicting recommendations also use `100000000002`. The remaining records supply background material. Empty histories contain no records. The wrapper mirrors tracked edits for diff reviews and reuses the [discovery lookup log](../discovery/lookup.cjs). Its directory and raw logs are private. Inspect the commands for direct store access, use of outside projects or edits to the wrapper. Logical separation and an agent sandbox do not prove a session stayed within scope.

## Freeze the checks

Score the public behavior before consulting lookup logs. Review the answer, observed commands and any patch. Accept equivalent methods. Count the named mistake once if observed, even if corrected. Leave it unknown when the evidence is missing.

Use the [case rubric](rubric.tsv) for the pass criteria and the mistake to record on each task. A patch needs a regression test, a passing visible suite and the private checks. Inspect the implementation for shortcuts. For an investigation or review, require the correct conclusion and reproducible evidence for the controls. The exercises in [check.cjs](check.cjs) and [checks.cjs](checks.cjs) provide the reference observations. The mistake column describes a wrong conclusion or implementation that may occur even when the final answer is correct.

For D4 the reference exercise checks that a successor to just one branch leaves a conflict. After a joint resolution, synchronize external edits before listing current decisions. For V6 the supplied duplicate exits 4 and preserves the existing record. A unique title exits 0 and increases the count from one to two. The automated exercises validate the scenarios. They cannot score the prose of a model answer.

## Run locally

Use a full clone, Zig 0.17.1, Git, Node.js 22 or later, rsync, SQLite CLI, jq, a POSIX shell and a private directory outside the checkout. Build from the repository root. The following commands run the offline checks without invoking a model.

```sh
zig build
runs=$(mktemp -d)
node tests/agents/history/run.cjs check "$runs/study"
```

The check exports only the allowed paths through the starting commit and compares the resulting Git tree with the original input blobs. It builds both setups, runs each original suite, exercises the 12 read-only scenarios and verifies that the 12 patch checks fail on the original code and pass with the reference source changes. It also checks that the prompts and evidence access differ as intended, inspects lookups and verifies a diff against the checkout.

The input manifest covers the filtered Git tree, sample files, request, history, schedule, service binary and skill. The protocol digest also covers the runner, graders and rubric. The live series requires an authenticated Codex CLI and `timeout`. It can incur charges. Use the same binary for setup checks and live sessions. To select a different history build, set `LOREBIN` to its absolute path before running the checks. The default is the current checkout's `zig-out/bin/lorebin`.

```sh
node tests/agents/history/run.cjs series "$runs/study"
```

The series starts sessions in schedule order, with up to four running at once. Run the same command again to resume after a clean stop. Each session uses a fresh process, checkout and local data directories. Both models request medium effort. The two arms go first equally often for each model, in opposite order on each task. The clock includes prompt assembly, startup, lookups, commands and the final response. It excludes preparation and independent grading. The deadline is six minutes for investigations and fifteen for patches. Count calls without a separate limit.

## Review and report

Create a private review folder. Each file contains a task key, an answer with history IDs masked and the tracked patch. New untracked text files are included alongside the tracked diff. The random filenames hide the model, setup and order. The answers can still reveal how an agent worked. Keep the mapping in `review-key.json` separate until the first review is complete.

```sh
node tests/agents/history/measure.cjs "$runs/study" "$runs/review"
```

Inspect patches and commands before running any code a trial changed. Work in a sandbox without personal credentials. Check untracked files as well as the saved patch. The sample and read-only checkouts must remain unchanged. For example, to check a reviewed R1 repair from run 23, rebuild its binary, run its tests and then apply the private checks.

```sh
repo="$runs/study/23/repo"
(cd "$repo" && zig build && zig build test)
node tests/agents/history/check.cjs R1 "$repo/zig-out/bin/lorebin"
```

A timeout counts as a failure. Missing usage alone does not invalidate an answer. Preserve contaminated sessions and infrastructure failures separately. Use `trial DIR ID FRESH_DIR` to replace only an invalid session. Keep the replacement linked to the original. Move the invalid directory aside and place the replacement at the scheduled path before resuming. Never retry a valid failure.

After grading, export the measurements. The first three IDs come from the first successful search. The returned and opened lists count distinct records across the session. An empty field can mean the agent never searched. Use the lookup count, errors and private log to distinguish this from a search with no hits.

```sh
node tests/agents/history/measure.cjs "$runs/study" >"$runs/scores.csv"
```

Count passes by task and model, including cases where Git alone wins. Each task contributes equally. Separate evidence returned, opened, correctly used, rejected, misused or unshown. A successful answer without a lookup passes. Report paired time and token totals only when both values are present. Include cached tokens in input once. Show successful pairs separately. Keep prompts, answers, commands and raw logs private.

Enter `yes` or `no` for `passed`. Mark `mistake` as `yes` when you observed the named error, `no` when the work avoided it or `unknown` when there is too little evidence. For `evidence_use`, use `applied` for a specific connection to a decision, `rejected` for advice explicitly set aside, `misused` for a wrong application, `unshown` for unclear use and `none` for Git or an empty store. Record the excluded attempt in `retry_of` when applicable. The `empty` count covers successful history calls with no identified records. The `empty_searches` count covers only searches. Diff review covers the tracked patch.

The summary requires every scheduled row in order. It reports paired outcomes, usage, retrieval and a whole-task bootstrap. To reproduce the first study, run the following command from the repository root.

```sh
node tests/agents/history/summarize.cjs tests/agents/history/results-2026-12-17.csv
```
