# Run the benchmark with Lorebin

The [standalone benchmark](../../benchmark/README.md) owns the cases, protocol, grader and reports. The [Lorebin adapter](adapter.cjs) and [documentation generator](compare.cjs) live here. You can run the standard comparison locally without an agent, an API key or a network connection.

## Compare Lorebin with two file baselines

From the repository root, use Node.js 20 or later and the project's Zig toolchain. Run `zig build benchmark` for a temporary directory, or choose a new directory as shown below. The benchmark builds Lorebin and tests the working tree. The final command shows which cases changed relative to word overlap.

```sh
runs=$(mktemp -d)/runs
zig build benchmark -- "$runs"
node benchmark report "$runs/overlap.json" "$runs/lorebin.json" --format json
```

Each history gets a separate project. The adapter saves each note as a finding titled `Project note`. It sends the original question to `recall` once and checks that every returned passage contains the complete note. Both file baselines get the same five notes, question, three-result limit and 2,400-byte budget.

The persistence test stores the text in an editable section. It repeats a write, edits the note, then removes it. After each step a separate process syncs the project and reads the full records. The adapter keeps the source-to-record mapping and text hashes outside the project. It reads the actual text from Lorebin.

## Check a candidate against an earlier build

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

For token counts, add `--tokens`. The optional tokenizer counts the printed output of each command with `o200k_base`. Install it outside the checkout to leave Lorebin and the standalone benchmark dependency-free.

```sh
tools=$(mktemp -d)
npm install --prefix "$tools" --ignore-scripts js-tiktoken@1.0.21
NODE_PATH="$tools/node_modules" node tests/benchmark/measure.cjs --tokens "$tools/results" "$before" zig-out/bin/lorebin
```

Add `--reader` only if you want to send the synthetic questions and actual CLI output to the OpenAI API. This uses `OPENAI_API_KEY` and incurs usage charges. Each build gets 128 trials. The reader can request one follow-up search per trial. Each lookup has its own three-note and 2,400-byte limit. The answer report includes input and output tokens for both model calls when a follow-up occurs. The ranking always scores the first lookup. Invalid predictions remain in the saved results and cause exit status 1.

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

## Check how a reader uses the notes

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

The check regrades the archived predictions and compares the generated files with the website. It runs before Pages deployment. The local commands do not publish anything. The standard report covers single-query retrieval and persistence. Report model answers and agent workflows separately.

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
