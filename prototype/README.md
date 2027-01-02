# One call to resume a Lorebin task

The production `lorebin context` command combines the task handoff, typed links, verification checks and decisions in one read. It uses Lorebin's existing Markdown records, SQLite index, search and Temporal Memory Protocol. The separate `lorebin-proto` binary provides the database-only comparison.

## Use context in an existing Lorebin project

Run `zig build` at the repository root and use `zig-out/bin/lorebin`. Run the following commands in a project with Lorebin records. Replace the sample slug, question and paths with the ones for your task.

```sh
lorebin context
lorebin context import-tail --context driver=2
lorebin context --file src/import.zig
lorebin context "Why did the import fail?"
lorebin context '{"task":"import-tail","conditions":["driver=2"],"question":"What batch size fits?"}' --json
```

In the JSON envelope, `.result.work.checkpoint` gives the task's objective, attempts, progress, verification and next step. Check `status`, `issues` and the live claim before acting. `choose` lists open tasks without selecting one. `review` flags a missing checkpoint or a condition to investigate. `blocked` includes unmet prerequisites and claims held by someone else. For local work, `.result.commands` contains only the actions the current agent can take. The receipt from `add --claim` includes the command to refresh the task in `.task_at_save.context`. An accepted suggestion ID opens its task. A reference to another checkout, such as `PROJECT/TASK`, returns no prepared writes.

The `needs` and `effects` lists use the directions from `tree ID`. A `via` field identifies the typed edge. File rules and additional evidence can also appear without a connecting edge. An `incomplete` issue reports omitted graph results. Use `tree ID --follow reasons` or `tree ID --follow effects` with a larger `--limit` and `--depth` for more.

The `decisions` list uses the rule resolver. Use a value only when its status is `resolved`. In `assessments`, use comparisons whose standing is `current` and applicability is `here`. Empty comparisons mean the fact has no recorded judgment. File checks need a recorded verification. Supply conditions with `--context` or the JSON array. A plain name such as `driver` also supplies the corresponding dependency version. The `tool.` and `dependency.` prefixes identify explicit version inputs.

Questions use local recall. Direct results appear in `matches` and linked records appear in `linked`. The comparison checks the same records, passages, links, weak warnings and unmatched terms for both commands.

## Try the separate SQLite prototype

Run these commands at the repository root with Zig 0.17.1. The optional build step puts both binaries under `zig-out/prototype`. The usual `zig build` still produces the existing CLI.

```sh
zig build prototype -Doptimize=ReleaseSafe
bin="$PWD/zig-out/prototype/lorebin-proto"
demo="$(mktemp -d)"
cd "$demo"
printf 'a\nb\nc\n' > rows.csv
"$bin" record <<'JSON'
{
  "base": 0,
  "items": [
    {"id":"count","kind":"observation","title":"The input has three lines","files":["rows.csv"]},
    {"id":"size","kind":"claim","title":"The sample fits one batch","links":[{"kind":"evidence","target":"count","judgment":"consistent"}]},
    {"id":"cap","kind":"decision","title":"Use batches of three","subject":"import.limit","files":["rows.csv"],"approved":true,"links":[{"kind":"depends_on","target":"size"}]},
    {"id":"import","kind":"task","title":"Import the sample","files":["rows.csv"],"links":[{"kind":"depends_on","target":"cap"}],"checkpoint":{"progress":"Prepared the input.","next":"Run the importer."}}
  ]
}
JSON
"$bin" context
"$bin" context size
"$bin" context "What batch size did we choose?"
printf 'd\n' >> rows.csv
"$bin" context
```

The first read resumes the only open task. The next shows what supports `size` and which work relies on it. The question uses ranked search. After the file changes, the final read reports `changed_file` and `stale_evidence`. The previous measurement can no longer support the claim about this input.

## What an agent can ask

| Call | What the response covers |
| --- | --- |
| `context` | Resume the only open task, list choices if several are open, or report that none are open. |
| `context ID` | Show the item, its dependencies, the items that depend on it, evidence and problems. |
| `context "question"` | Return up to three full-text matches and three linked leads. An exact ID takes precedence. |
| `context '{"files":["rows.csv"]}'` | Find active items scoped to those paths and work they affect. |
| `context '{"task":"import","conditions":["driver=2"],"question":"batch size"}'` | Check the task against the supplied environment and include search results. |
| `record` | Read a JSON batch from standard input. Return the committed version, item IDs and whether the request was a replay. |

Run the executable from the same directory each time. The only durable store is `.lorebin-prototype/memory.db` there. It has no connection to the project's `.lorebin` directory. This is a local experiment with trusted writers. It has no authorization, synchronization, history replay or migration from the Temporal Memory Protocol.

### Write a checkpoint

Use the `version` from the last read as the next batch's `base`. Each item replaces the complete prior value at that ID, including its outgoing links. A batch can refer to later items in the same write. A task checkpoint accepts `progress`, `attempts`, `checks` and `next`. Supply a nonempty `next` in a checkpoint for open work. Use `outcome` to mark work `completed` or `cancelled`. An optional batch `question` adds search terms to its items.

SQLite commits all items, file fingerprints, links, search entries and the receipt together. After a lost reply, retry the same batch. Replaying a receipt returns its original version. A different write against an old version fails with `StaleBase` and the current version. An optional `request` key guards against reusing a request name for different content.

### Read the result

- `work` is the selected item. `needs` follows `requires`, `depends_on` and `evidence` and includes approved decisions for the selected files. `effects` follows those links in reverse. The graph walk is independent of the search limit.
- `requires` blocks a task until its prerequisite completes. `supersedes` identifies replacements of the same kind. `conflicts_with` works in both directions. Approved decisions with different wording on the same subject and overlapping scope also prompt review.
- `assessments` reports judgments made on observations. A claim can be unassessed. A changed observation, missing condition or changed file can invalidate a judgment. `issues` also flags new decisions, changed dependencies and conflicting evidence. The agent supplies current `key=value` conditions. The CLI fingerprints regular files up to 8 MiB and treats missing, unreadable, oversized and symlinked inputs as unverifiable.
- `resume` means the recorded checks found no blocking issue. The agent still has to evaluate unassessed claims and run the next check. A checkpoint records what the writer reported. The CLI never executes a stored command.
- `matches` contains search leads. FTS5 ranks the words in titles, bodies and hints. Shared neighbors and lexical matches receive more weight when selecting linked leads. Excerpts share a 2,400-byte budget and mark omissions with `partial`. A `weak` warning means no direct excerpt or title covered enough literal question words. The graph response has no size cap.

## Reproduce the comparison

Use a full Git checkout with Node.js 24 or later, Git and tar. Run these commands from the repository root.

```sh
zig build prototype -Doptimize=ReleaseSafe
node --test prototype/prototype.test.cjs
node prototype/compare.cjs
node prototype/compare.cjs --held
```

The default comparison uses the open questions. The last command includes the held-out sets. Both print JSON and use isolated temporary checkouts and home directories. To include the two historical handoff readers, set `LOREBIN_BASELINE` to a Lorebin executable that supports `show ID --handoff`. The current binary creates the records and both binaries read the same checkouts. The [saved run](results.json) includes binary hashes, timing percentiles, missed case IDs and paired differences.

On an Apple M6 with Node.js 26.15.1 and ReleaseSafe builds, the full comparison took 16.80 seconds before batching and 3.93, 3.93 and 4.07 seconds afterward. The new runs included the historical readers and an extra `recall --brief` comparison on all 180 queries. Scores, missed IDs, call counts and median bytes matched for every method present in both versions. Without a historical binary, the open set took 2.40 seconds and the full set took 3.67 seconds. The saved run against `37bb706` took 4.31 seconds and reproduced all scores, misses, call counts and median byte counts.

### Can a fresh reader continue?

[The handoff test](handoff.cjs) reproduces a dropped CSV row and checks the fix once. One writer uses the verified file to prepare independent checkouts, each with a scenario-specific next step. The writer exits. A new process reads the same checkout with the task identifier and any available driver version. It must recover the exact progress, failed attempt and next step, then choose whether to continue, retest, check the environment, wait or review. These are scripted readers. The test measures what the interfaces expose and does not measure a model's ability to select tools or finish the job.

| Memory available to the reader | Recovered | Correct action with recovery | Reads | Median bytes | Median ms | p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| None | 0/12 | 0/12 | 0 | 0 | 0 | 0 |
| Original Markdown handoff | 12/12 | 8/12 | 1 | 364 | 0.05 | 0.22 |
| Updated Markdown handoff | 12/12 | 12/12 | 1 | 364 | 0.03 | 0.04 |
| Previous Lorebin handoff | 12/12 | 6/12 | 1 | 1,206 | 2.03 | 3.03 |
| Previous handoff with three more reads | 12/12 | 12/12 | 4 | 5,519 | 7.26 | 8.00 |
| Lorebin context | 12/12 | 12/12 | 1 | 1,724 | 2.69 | 3.01 |
| SQLite prototype | 12/12 | 12/12 | 1 | 1,013 | 1.69 | 1.90 |

All memory readers handled a clean checkout, an unrelated file edit, a changed or deleted input, an unmet prerequisite and a decision on another file. The historical `show --handoff` reader missed a changed or unknown driver. Both it and the original Markdown file missed a replacement, a conflict, contrary evidence and a newly applicable decision. The longer Lorebin sequence added `show --evidence`, `show --trace --follow reasons` and `recall --file ... --type rule`. This was one working sequence. Shorter sequences may exist.

The no-memory reader has no way to recover the writer's unique next-step string. Both Markdown readers parse fixed fields, compare the driver and hash the input themselves. The updated variant receives the later decisions and evidence in that same file. A system using it would need to keep every affected handoff current. The prototype follows shared records when the agent reads a task.

Three separate Node processes each read all the checkouts. Each CLI call launches a fresh executable. The benchmark checks that all three readers return identical answers. Scores count each scenario once. Read times include CLI startup and response parsing, excluding the Node worker's startup. Markdown uses direct file access inside Node. Reads count memory lookups and bytes count the returned text or JSON. The median original checkpoint cost was three writes and 20.14 ms with Lorebin, one write and 2.30 ms with the prototype and one write and 0.08 ms with the original Markdown handoff. These costs exclude project setup, subsequent changes, model inference and any network round trips.

### Can it find information from a question?

[The retrieval test](discovery.cjs) reuses the repository's [questions and graders](../benchmark/README.md). Each question gets one CLI call. The open cases guided development. On all 180 queries, including the negative controls, `context` matched `recall --local` on direct matches, passages, linked results, weak warnings and unmatched terms.

The agent guide starts with `context QUESTION`. Its previous default, `recall --brief QUESTION`, returned one main passage per record. Both defaults found the right record on 11 of the 18 held-out project questions. The extra passages exposed the required sentence on three more questions (project-08, project-20 and project-22), without losing any of the six earlier answers. An additional plain-text check on these 18 questions found the same gains. Median terminal output grew from 2,892 to 3,722 bytes. The table uses JSON responses.

| Measure | Brief recall | Local recall | Lorebin context | SQLite prototype |
| --- | ---: | ---: | ---: | ---: |
| All required linked records, open | 52/66 | 52/66 | 52/66 | 48/66 |
| All required linked records, held out | 34/44 | 34/44 | 34/44 | 31/44 |
| Extra records across the 44 questions | 133 | 133 | 133 | 129 |
| Weak warnings on complete held-out linked answers | 2/34 | 2/34 | 2/34 | 27/31 |
| Warnings or empty results on unanswerable linked questions, held out | 1/4 | 1/4 | 1/4 | 4/4 |
| Right project record in top three, held out | 11/18 | 11/18 | 11/18 | 11/18 |
| Exact project evidence, open | 14/18 | 16/18 | 16/18 | 14/18 |
| Exact project evidence, held out | 6/18 | 9/18 | 9/18 | 9/18 |
| Warnings or empty results on unrelated project questions, held out | 9/12 | 9/12 | 9/12 | 11/12 |
| Median held-out linked lookup | 2.57 ms | 2.47 ms | 2.45 ms | 1.97 ms |
| Median held-out project lookup | 7.00 ms | 7.23 ms | 6.77 ms | 2.74 ms |
| Median held-out project output | 5,516 bytes | 6,369 bytes | 6,454 bytes | 3,026 bytes |

The linked cases allow three direct matches and three linked records. On the held-out set, current Lorebin alone solved five questions and the prototype alone solved two. Both missed eight. The prototype found the results of past work more often (6/8 versus 4/8) and the reasons for decisions less often (4/12 versus 7/12). The high warning rate could cause extra tool calls even when the answer is present.

The importer maps tasks directly, notes to observations, facts to claims and rules to approved decisions. It preserves prerequisites, supersession and evidence. It approximates other typed relationships as dependencies and skips generic citations. The `sparse` control keeps only prerequisites, replacements, assumptions, implementations, extensions and support. This reduced the prototype's held-out score to 28/44. Mapping relationships loses distinctions, so the comparison measures the combined effect of representation, ranking and output.

The project cases use 182 records from the pinned snapshot `3394ea6`. The prototype indexes their titles, body paragraphs and non-action metadata as text. Each reader gets up to three direct records and 2,400 bytes of passages. The grader checks for the exact supporting sentence in the right record. It does not award credit for returning the ID alone.

## What this establishes

The scripted readers can recover the same information in one call using the existing Lorebin records. Updated Markdown also passed all handoff cases. These results support assembling current information at read time. Live agents may make different decisions about which tools to call or whether to investigate a warning.
