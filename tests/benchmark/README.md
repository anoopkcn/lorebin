# Run the benchmark with Lorebin

The [standalone benchmark](../../benchmark/README.md) defines the cases, protocol, grader and reports. The [comparison script](compare.cjs) uses the [Lorebin adapter](adapter.cjs) to run the standard comparison locally without an agent, an API key or a network connection.

The [transfer experiment](transfer/README.md) compares local measurements with prose and structured measurements from a connected project. Six synthetic workloads test when a previous optimization helps and when copying it would violate a local requirement.

The [discovery experiment](discovery/README.md) lets agents choose their own queries on six new projects. It compares local recall, connected search and connected recall, then replays the same queries across all three commands.

The [corroboration experiment](corroboration/README.md) tests whether connected recall can distinguish copies from independent measurements. It compares 38 reports of 22 SQLite imports and measures the effect of up to 999 reports of one run on a three-record result.

The [design experiments](design/README.md) test the revised candidate selection with up to 10,000 observations, replay historical questions and measure reads during edits. They also exercise two queue prototypes with competing workers, lost replies and a restored database.

The [skill comparison](skills/README.md) tests the complete current and proposed guides on the new CLI. It checks six questions and six changes to project state with GPT-6.1 Terra and Claude Sonnet 5.5.

The [30-task benchmark](project/README.md) tests Sonnet 5.5 and GPT-6.1 Terra on the same Lorebin source with Git history alone, the original project records alone and both together. The [results](project/RESULTS.md) cover diff reviews, investigations, past measurements and questions with missing information.

The [earlier historical benchmark](history/README.md) covers [two investigations and two code changes per model](history/RESULTS.md) on three checkouts. Both setups keep Git history. Only one includes the records that existed at each revision.

The [synthetic study](sessions/README.md) separately compares project files alone, searchable Markdown notes and the same notes with one automatic Lorebin search. Those sessions had no Git history. You can [inspect the results](sessions/RESULTS.md) and regrade the answers offline.

## Run the offline report

Run `zig build benchmark` from the repository root with Node.js 20 or later and the project's Zig toolchain. It builds Lorebin and prints the directory containing `report.md`, `summary.json` and the raw runs.

For exact token counts, install the pinned tokenizer once with `npm ci --prefix tests/benchmark --ignore-scripts`. The benchmark itself stays offline. Without the package, it labels estimates based on four bytes per token. Compare token totals only when both runs use the same encoding.

To keep a baseline, choose a new directory.

```sh
runs=$(mktemp -d)/runs
zig build benchmark -- "$runs"
```

| What the report measures | How to read it |
| --- | --- |
| Retrieval | The first result should help answer the question. A complete search finds all required notes in the first three. Mean reciprocal rank (MRR) rewards finding a useful note early. |
| Prompt wording | Each question runs again with workspace instructions and a requested response format. The report names any case that loses a useful first result or complete evidence. |
| Typo resistance | Each original question gets one spelling mistake. The report counts exact corrections, identical rankings and searches that lost a useful first result or complete evidence. |
| Output | Bytes and tokens cover everything printed by the first lookup on all 64 histories, including headings and notices. Divide that total by the number of complete searches to get the cost per success. |
| Knowledge gaps | Twelve histories lack a complete answer but can still contain related notes. A separate control asks a question about another project. Every note returned in that control counts as irrelevant. |
| Structured evidence | A separate project tests whether an approved rule or recorded measurement supports a value. The report counts correct resolutions, unknowns and conflicts independently. |
| Persistence | Each of 16 sequences checks the saved notes after an initial write, a repeated write, a correction and a deletion. |
| Latency | The adapter timings include the adapter process. The CLI timings cover just the `recall` process. Both report the median and 95th percentile in milliseconds. |

Each history gets a separate project. The adapter saves each note as a fact titled `Project note`. It sends the original question to `recall` once and checks that every returned passage contains the complete note. Both file baselines get the same five notes, question, three-result limit and 2,400-byte budget.

The CLI replay saves `clean-rank.json`, `typo-rank.json` and the generated `typos.json` pack. For each of the 16 base histories, the benchmark also asks the previous question in the [standard pack](../../benchmark/packs/standard.json). The first history gets the last question. The `unrelated` field in the clean rows stores those extra searches. They do not affect the main retrieval scores, latency, output totals or reader inputs.

The `prompt` field in each clean row stores the longer question and its hits. The same grader checks both wordings against the same history. A loss on either retrieval check fails the run. The [project benchmark](project/README.md#check-retrieval-without-running-an-agent) also tests tool instructions and response formatting separately on historical questions.

The [structured cases](evidence.cjs) use `resolve` and exact metric lookups. Four cases check values and their sources. Twelve require `unknown` when evidence is missing or inapplicable. Two require `conflict` when applicable sources disagree. Both unresolved outcomes must leave the value unset. The benchmark saves expected and actual fields in `evidence.json` and fails on a mismatch. These checks are independent of the twelve partial histories in the text benchmark. Only a reader run measures whether an agent recognizes missing evidence in prose.

The persistence test stores the text in an editable section. It repeats a write, edits the note, then removes it. After each step a separate process syncs the project and reads the full records. The adapter keeps the source-to-record mapping and text hashes outside the project. It reads the actual text from Lorebin.

## Compare Lorebin with Git and Markdown

The [engineering pack](../../benchmark/README.md#try-the-engineering-cases) tests 12 questions against four histories each. All three methods search the same eight notes per history. Git returns recent matching commit messages. Markdown ranks files by word overlap. Lorebin imports findings with identical titles and runs `recall`. Each search gets three results and 2,400 bytes.

```sh
zig build benchmark -- --pack engineering
zig build benchmark -- --pack engineering --extra 1000
```

Both runs are offline and require Git. The second adds 1,000 background notes per history with seed 42. Use `--baseline DIR` with a matching engineering run to check Lorebin for lost first results or incomplete searches. The default pack still handles persistence, typo recovery and CLI output.

Add `--reader` to an engineering run only if you want to send the synthetic questions and retrieved notes to the paid model API. This requires `OPENAI_API_KEY` and makes 144 requests. The same reader gets one attempt per history and method. The report separates search latency from reader latency and includes input and output tokens. Invalid replies count as failures and cause a nonzero exit after the report is saved.

### Inspect the recorded comparison

The [saved runs](runs/2026-12-18) include the predictions from all three methods and the earlier Lorebin build. Regrade them offline from the repository root.

```sh
pack=benchmark/packs/engineering.json
dir=tests/benchmark/runs/2026-12-18
node benchmark report "$dir/git.json" "$dir/markdown.json" "$dir/previous.json" "$dir/lorebin.json" --pack "$pack"
node benchmark report "$dir"/*-answer.json --pack "$pack"
```

We fixed the pack before running the comparison and inspected failures on the first eight questions to improve ranking. We checked the last four separately. All cases are now public. The Git strategy is sensitive to recent distractions. The reader scores measure one response to the selected notes, including correct abstentions on missing evidence. They do not measure an agent exploring a repository.

## Check a candidate against an earlier build

After making changes, pass the saved directory to the next run.

```sh
zig build benchmark -- --baseline "$runs"
```

The command fails if any case loses a useful first result, complete evidence or a persistence check. It also fails if an unrelated search that previously returned nothing starts returning notes. Older directories without CLI replay files still support the original retrieval and persistence checks. A positive byte or token change means more output. A dash means the runs lack comparable measurements.

For a case-by-case comparison against word overlap in a single run, use `node benchmark report "$runs/overlap.json" "$runs/lorebin.json" --format json`.

### Compare two executables

Save a copy of the earlier executable before rebuilding. Set `before` to its path. Run both binaries with the same benchmark. The gate prints the case IDs and lost checks, including losses hidden by improvements elsewhere. Replace `rank` with `state` in both runs to check persistence.

```sh
zig build
comparison=$(mktemp -d)
node benchmark run rank tests/benchmark/adapter.cjs \
  --target "$before" --label before --out "$comparison/before.json"
node benchmark run rank tests/benchmark/adapter.cjs \
  --target zig-out/bin/lorebin --label candidate --out "$comparison/candidate.json"
node benchmark report "$comparison/before.json" "$comparison/candidate.json" --gate
```

The report rejects comparisons across runner versions.

## Measure spelling recovery and output size

The [CLI measurement](measure.cjs) uses the standard benchmark twice. It first runs the original questions, then swaps two different adjacent letters near the middle of the longest eligible lowercase word in each question. It keeps all histories, answers, evidence requirements and limits unchanged. The four histories of each question get the same typo.

The bulk importer gives the notes stable numeric IDs. Each trial runs a new `recall` process and checks the text printed under each ID against the original note. The saved ranking includes stdout and its byte count. Pass one or more binaries in comparison order.

```sh
out=$(mktemp -d)/results
node tests/benchmark/measure.cjs "$out" "$before" zig-out/bin/lorebin
node benchmark report "$out/clean-build-1-rank.json" "$out/clean-build-2-rank.json" --gate
node benchmark report "$out/typo-build-1-rank.json" "$out/typo-build-2-rank.json" --pack "$out/typos.json"
```

Use `--format json` to see each change in the first result and in complete evidence. A typo can accidentally put a useful note first. Restoring the original order in that case can fail `--gate` even when all required notes stay in the top three.

For exact `o200k_base` counts in this separate replay, install the tokenizer as described above and add `--tokens`.

```sh
node tests/benchmark/measure.cjs --tokens "$(mktemp -d)/results" "$before" zig-out/bin/lorebin
```

## Run the optional paid reader

Use `--reader` only if you want to send the synthetic questions and actual CLI output to the OpenAI API. This uses `OPENAI_API_KEY` and incurs usage charges. The benchmark makes 128 initial requests. The reader can ask for one follow-up search per trial, for a maximum of 256 requests. Each lookup has its own three-note and 2,400-byte limit.

```sh
zig build benchmark -- --reader
```

The reader table counts valid correct answers and checks whether each answer cites exactly the required evidence from the records shown. On gaps the reader must return `unknown` with no citations to count as an abstention. Usage includes both calls when a follow-up occurs. Invalid predictions remain in `clean-answer.json` and `typo-answer.json` and cause exit status 1. The ranking always scores the first lookup.

To run only the reader replay for two binaries, use the same flag with `measure.cjs`. Each binary incurs its own charges.

```sh
out=$(mktemp -d)/results
node tests/benchmark/measure.cjs --reader "$out" "$before" zig-out/bin/lorebin
node benchmark report "$out/clean-build-1-answer.json" "$out/clean-build-2-answer.json"
node benchmark report "$out/typo-build-1-answer.json" "$out/typo-build-2-answer.json" --pack "$out/typos.json"
```

## Check retrieval in a larger history

Use the [bulk importer](import.cjs) to add 1,000 background notes per history. It writes the Markdown records in source order and runs `sync` once. The same adapter checks the passages returned by `recall`. Use the same importer and seed for both builds. The total time includes the bulk import, so compare read times separately.

```sh
zig build
large=$(mktemp -d)/large.json
node benchmark run rank tests/benchmark/import.cjs --target zig-out/bin/lorebin \
  --extra 1000 --seed 42 --label large --out "$large"
node benchmark report "$large"
```

## Give the reader a fixed set of notes

The [optional reader](../../benchmark/README.md#try-the-optional-model-reader) sends the questions and retrieved notes to the OpenAI API. It requires `OPENAI_API_KEY` and incurs usage charges. The regular benchmark stays offline.

Use the `runs` directory from the standard comparison. The first command makes one request per history. If the reader returns an invalid answer, the command exits with status 1 and saves the run. The report includes those failures.

```sh
node benchmark run answer benchmark/adapters/reader.cjs \
  --context "$runs/lorebin.json" --label Lorebin --out "$runs/answers.json"
node benchmark report "$runs/answers.json"
```
