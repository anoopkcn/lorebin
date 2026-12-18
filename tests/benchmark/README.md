# Run the benchmark with Lorebin

The [standalone benchmark](../../benchmark/README.md) owns the cases, protocol, grader and reports. The [Lorebin adapter](adapter.cjs) and [documentation generator](compare.cjs) live here. You can run the standard comparison locally without an agent, an API key or a network connection.

## Run the offline report

Run `zig build benchmark` from the repository root with Node.js 20 or later and the project's Zig toolchain. It builds Lorebin and prints the directory containing `report.md`, `summary.json` and the raw runs. See the [latest comparison](#first-result-accuracy) for an example.

For exact token counts, install the pinned tokenizer once with `npm ci --prefix tests/benchmark --ignore-scripts`. The benchmark itself stays offline. Without the package, it labels estimates based on four bytes per token. Compare token totals only when both runs use the same encoding.

To keep a baseline, choose a new directory.

```sh
runs=$(mktemp -d)/runs
zig build benchmark -- "$runs"
```

| What the report measures | How to read it |
| --- | --- |
| Retrieval | The first result should help answer the question. A complete search finds all required notes in the first three. Mean reciprocal rank (MRR) rewards finding a useful note early. |
| Typo resistance | Each original question gets one spelling mistake. The report counts exact corrections, identical rankings and searches that lost a useful first result or complete evidence. |
| Output | Bytes and tokens cover everything printed by the first lookup on all 64 histories, including headings and notices. Divide that total by the number of complete searches to get the cost per success. |
| Knowledge gaps | Twelve histories lack a complete answer but can still contain related notes. A separate control asks a question about another project. Every note returned in that control counts as irrelevant. |
| Persistence | Each of 16 sequences checks the saved notes after an initial write, a repeated write, a correction and a deletion. |
| Latency | The adapter timings include the adapter process. The CLI timings cover just the `recall` process. Both report the median and 95th percentile in milliseconds. |

Each history gets a separate project. The adapter saves each note as a finding titled `Project note`. It sends the original question to `recall` once and checks that every returned passage contains the complete note. Both file baselines get the same five notes, question, three-result limit and 2,400-byte budget.

The CLI replay saves `clean-rank.json`, `typo-rank.json` and the generated `typos.json` pack. For each of the 16 base histories, the benchmark also asks the previous question in the [standard pack](../../benchmark/packs/standard.json). The first history gets the last question. The `unrelated` field in the clean rows stores those extra searches. They do not affect the main retrieval scores, latency, output totals or reader inputs.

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

You can still score the [archived runs](../../website/docs/benchmark) together. The report rejects comparisons across runner versions.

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

## Refresh the website

Collect a standard run from a clean version of the application source. Review the raw results first. Run these commands with the same `runs` directory to replace the local table, four run files and [per-history scores](../../website/docs/benchmark/trials.csv).

```sh
node tests/benchmark/compare.cjs docs "$runs"
node tests/benchmark/compare.cjs check
```

The website shows how often each search method found all the necessary notes in the first three results. The check regrades the [archived runs](../../website/docs/benchmark) and verifies the table and CSV before Pages deployment. The local commands leave the surrounding text and the studies below unchanged.

## First-result accuracy

On 18 December 2026 the new ranking put a useful note first in 14 more histories. No history lost a useful first result. The same 14 improved with a typo. The benchmark counts a first result as useful when it supplies at least one piece of the required evidence.

| CLI replay | Useful first | Mean reciprocal rank | Complete in three | Printed tokens |
| --- | ---: | ---: | ---: | ---: |
| Original, before | 37/52 | 0.846 | 52/52 | 8,755 |
| Original, after | 51/52 | 0.990 | 52/52 | 8,755 |
| One typo, before | 37/52 | 0.846 | 52/52 | 9,283 |
| One typo, after | 51/52 | 0.990 | 52/52 | 9,283 |

Both builds returned the same set of notes for each of the 128 searches. The order changed in 17 histories for each spelling. The report shows zero new passes because that column counts complete searches. All 16 unrelated searches stayed empty, and all 12 histories with partial evidence still returned related notes.

Eleven gains came from notes that cover different parts of a question and share a distinctive word. Three came from breaking ties in favor of a passage where the matching words appear closer together. In the remaining miss, the old retry limit appeared first and its replacement second. Both notes were plain findings without a `SUPERSEDES` link.

The [per-history results](../../website/docs/benchmark/first-result-2026-12-18.csv) list source numbers in rank order. Blank scores mark histories with insufficient evidence. The CLI comparison used local binaries with SHA-256 prefixes `a39b615c08da` and `fa0464903347`. Token counts use `o200k_base` across all 64 searches per spelling. We used the public cases to develop the ranking. No model answered the questions in this run.

The last two groups in the CSV compare the new build with the [17 December runs](../../website/docs/benchmark/recall-2026-12-17). With 1,000 extra notes per history, useful first results rose from 37/52 to 51/52 and complete searches stayed at 52/52. On four additional questions, useful first results rose from 6/12 to 12/12, while complete searches stayed at 6/12. Those runs measured retrieval only.

## When recall returns nothing

The new word matching rule removed all 13 notes returned by searches on unrelated histories. It left the output of the 64 original searches and the 64 misspelled searches byte for byte identical to the earlier build.

| Unrelated searches | Before | After |
| --- | ---: | ---: |
| Searches returning no notes | 9/16 | 16/16 |
| Irrelevant notes returned | 13 | 0 |
| Printed tokens | 692 | 96 |

The 86% saving applies to the 16 unrelated searches only. Each empty result still prints a six-token message. The 12 gaps in the standard set are different. They contain related notes but lack enough evidence for an answer. Both builds returned notes for all 12.

| Questions | Useful first | Complete in three | Printed tokens |
| --- | ---: | ---: | ---: |
| Original | 37/52 | 52/52 | 8,755 |
| One typo | 37/52 | 52/52 | 9,283 |

Lorebin corrected the misspelled word in 60 of 64 histories. The original and misspelled queries returned the same notes in the same order in 61 histories. These figures measure retrieval and CLI output. No model answered the questions in this comparison.

The [per-search CSV](../../website/docs/benchmark/recall-2026-12-18.csv) covers two local builds tested on 18 December 2026. The SHA-256 prefixes of the binaries were `1a783043ece3` before and `a39b615c08da` after. Each row lists source numbers in rank order, starting at one. Blank first-result and completeness scores mark questions without sufficient evidence. The `same_output` column compares the two builds for the same query. Token counts use `o200k_base`.

We used the public examples to develop the rule. In a broader check, we paired each of the 16 questions with all 15 other base histories. The number of searches returning notes fell from 97 to 6 out of 240. Different histories can share a topic, so a nonempty result in that check is not necessarily a mistake.

## Recall study

On 17 December 2026 we compared the ranking in `a92ffb5` with the change in `784e86b`. The [saved runs](../../website/docs/benchmark/recall-2026-12-17) used the same five notes, question and limits for each pair. The first result stayed the same in all 64 histories. All 15 gains came from finding supporting notes for five questions.

| What the search returned | Earlier ranking | Related notes together |
| --- | ---: | ---: |
| Complete evidence when one note sufficed | 23/23 | 23/23 |
| Complete evidence when several notes were needed | 14/29 | 29/29 |
| Complete evidence with 1,000 extra notes per history | 37/52 | 52/52 |
| Complete evidence on four additional questions | 0/12 | 6/12 |

The longer histories used seed 42. Median read time went from 60 to 61 ms in one run. The additional questions covered failover, speech models, sensors and routers. The new ranking still missed the measurement when two sensors shared a name or when a router's buffer count was expressed in slots. We used both sets of questions during development, so these results cannot predict performance on unseen projects.

### Answers and citations

The [reader](../../benchmark/adapters/reader.cjs) made one request per history and condition with no retries. It received the question and selected notes in rank order. We checked the reader inputs against the saved rankings. The control supplied only the minimum evidence from the answer key.

| Notes supplied | Correct | Correct with exact citations | Invalid replies | Total tokens |
| --- | ---: | ---: | ---: | ---: |
| Earlier ranking | 43/64 | 34/64 | 1 | 11,653 |
| Related notes together | 52/64 | 40/64 | 2 | 11,630 |
| Minimum evidence | 59/64 | 52/64 | 0 | 9,378 |

On the 15 histories with newly complete evidence, the reader went from 3 correct answers to 12. Six of those 12 cited exactly the required notes. Across all histories, eight answers gained full credit and two lost it. Numbers returned as strings counted as failures. The model could not search for more notes, and its answers can vary between runs.

### Recheck the study offline

Run these commands from the repository root. Each comparison uses the same runner for both sides. The reader runs predate the change to how the runner passes large inputs. These commands score the saved replies without contacting the model.

```sh
study=website/docs/benchmark/recall-2026-12-17
node benchmark report "$study/rank-before.json" "$study/rank-after.json" --gate
node benchmark report "$study/large-before.json" "$study/large-after.json" --gate
node benchmark report "$study/examples-before.json" "$study/examples-after.json" --pack "$study/examples.json"
node benchmark report "$study/reader-before.json" "$study/reader-after.json" "$study/reader-support.json"
```
