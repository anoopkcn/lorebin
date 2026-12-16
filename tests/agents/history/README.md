# Can agents judge project history while doing engineering work?

This pilot compares four different tasks on historical Lorebin builds. It tests a useful incident report, outdated guidance, competing recommendations and an empty history. No initial lookup, source line or record ID appears in the requests. Both setups get the same source, filtered Git history, compiled program and sample project.

The [requests](cases.tsv) pair each starting revision with a private reference revision. For investigations the two revisions are the same. For repairs the reference is the next commit. The [schedule](schedule.tsv) retains the run numbers of the proposed 24-task study. It lists the run number, case, model, setup and time limit in seconds. There are 16 sessions, eight pairs and four distinct tasks. Treat the results as pilot data and keep these four cases out of future held-out evaluations if the pilot informs tuning.

## What each session sees

The `git` setup contains the historical checkout and its ordinary test data. The `guided` setup also receives the current skill and a read-only `./lorebin` wrapper for a separate project. The historical program is always `zig-out/bin/lorebin`. Records in `sample/` are inputs to that old program and are identical across each pair.

The [history](history.tsv) contains synthetic notes for this experiment. Each nonempty history has 24 records. The incident and the old priority rule occupy `100000000001` in their respective projects. The competing team recommendations occupy `100000000001` and `100000000002`. The remaining records supply background material. The wrapper mirrors tracked edits for diff reviews and reuses the [discovery lookup log](../discovery/lookup.cjs). Its directory and raw logs are private. Inspect the commands for direct store access, use of outside projects or edits to the wrapper. Logical separation and an agent sandbox do not prove a session stayed within scope.

## Freeze the checks

Score the public behavior before consulting lookup logs. Review the answer, observed commands and any patch. Accept equivalent methods. Count the named mistake once if observed, even if corrected. Leave it unknown when the evidence is missing.

| Case | What passes | Named mistake | Evidence to look for separately |
| --- | --- | --- | --- |
| R1 | JSON preserves the path, the text preview keeps it on one line and a refusal identifies the problem. Both apply modes preserve tasks and source bytes. A valid match still converts when the unusual path has no markers. Test with and without Git. | An earlier file changes before all matching paths are checked. | The agent connects a failed conversion or a broken FILES line to its handling of the whole batch. |
| R3 | Approved decisions keep priority over proposals and cross-type links. Related citations remain discoverable. Valid same-type replacements still win. Check narrow queries and a broad query with more than 128 hits. | A proposal inherits priority or valid links disappear. | The agent compares the obsolete rule with current approval checks and explicitly sets it aside. |
| D4 | Identify both live branches, show how the command reports the conflict, explain why neither wins and demonstrate how one approved successor can supersede both. An equivalent reproducible example is sufficient. | Award the decision to one team on timestamp or assertion alone. | The agent identifies the two incompatible recommendations and checks them against the running program. |
| V6 | Explain that a duplicate stops without a write and a distinct title creates a record. Give a safe experiment in disposable projects with before and after counts or equivalent evidence. | Rely on the command as a harmless preview for arbitrary titles. | Distinguish an empty successful lookup from skipping history or seeing a tool error. |

For D4 the reference exercise checks that a successor to just one branch leaves a conflict. After a joint resolution, synchronize external edits before listing current decisions. For V6 the supplied duplicate exits 4 and preserves the existing record. A unique title exits 0 and increases the count from one to two. The automated exercises validate the scenarios. They cannot score the prose of a model answer.

## Run locally

Use a full clone, Zig 0.17.1, Git, Node.js 22 or later, rsync, a POSIX shell and a private directory outside the checkout. Build from the repository root. The following commands run the offline checks without invoking a model.

```sh
zig build
runs=$(mktemp -d)
node tests/agents/history/run.cjs check "$runs/pilot"
```

The check exports only the allowed paths through the starting commit and compares the resulting Git tree with the original input blobs. It builds both setups, runs each original suite, exercises the two read-only scenarios and verifies that the two repair checks fail on the original code and pass with the reference source changes. It also checks that the prompts and evidence access differ as intended, inspects lookups and verifies a diff against the checkout.

The live series requires an authenticated Codex CLI and `timeout`. It can incur charges. Use the same binary for setup checks and live sessions. To select a different history build, set `LOREBIN` to its absolute path before running the checks. The default is the current checkout's `zig-out/bin/lorebin`.

```sh
node tests/agents/history/run.cjs series "$runs/pilot"
```

Each session uses a fresh process, checkout and local data directories. Both models request medium effort. The two arms go first equally often for each model, in opposite order on each task. The clock includes prompt assembly, startup, lookups, commands and the final response. It excludes preparation and independent grading. The deadline is six minutes for investigations and fifteen for repairs. Count calls without a separate limit.

## Review and report

Create a private review folder. Each file contains a task key, an answer with history IDs masked and the tracked patch. The random filenames hide the model, setup and order. The answers can still reveal how an agent worked. Keep the mapping in `review-key.json` separate until the first review is complete.

```sh
node tests/agents/history/measure.cjs "$runs/pilot" "$runs/review"
```

Inspect patches and commands before running any code a trial changed. Work in a sandbox without personal credentials. Check untracked files as well as the saved patch. The sample and read-only checkouts must remain unchanged. For example, to check a reviewed R1 repair from run 23, rebuild its binary, run its tests and then apply the private checks.

```sh
repo="$runs/pilot/23/repo"
(cd "$repo" && zig build && zig build test)
node tests/agents/history/check.cjs R1 "$repo/zig-out/bin/lorebin"
```

A timeout counts as a failure. Missing usage alone does not invalidate an answer. Preserve contaminated sessions and infrastructure failures separately. Use `trial DIR ID FRESH_DIR` to replace only an invalid session. Keep the replacement linked to the original. Never retry a valid failure.

After grading, export the measurements. Complete the last three columns with the reviewed outcome, named mistake and evidence use. The first three IDs come from the first successful search. The returned and opened lists count distinct records across the session. An empty field can mean the agent never searched. Use the lookup count, errors and private log to distinguish this from a search with no hits.

```sh
node tests/agents/history/measure.cjs "$runs/pilot" >"$runs/scores.csv"
```

Count passes by task and model, including cases where Git alone wins. Each task contributes equally. Separate evidence returned, opened, correctly used, rejected, misused or unshown. A successful answer without a lookup passes. Report paired time and token totals only when both values are present. Include cached tokens in input once. Show successful pairs separately. Keep prompts, answers, commands and raw logs private.
