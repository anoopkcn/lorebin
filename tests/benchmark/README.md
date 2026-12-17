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
