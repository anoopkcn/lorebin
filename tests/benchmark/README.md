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

## Check a candidate against the archived build

The [archived runs](../../website/docs/benchmark) can be scored again without rebuilding the systems. Give the candidate a different label. A failed gate prints the case IDs and lost checks, including losses hidden by improvements elsewhere. Replace `rank` with `state` and `lorebin.json` with `state.json` to check persistence.

```sh
zig build
candidate=$(mktemp -d)/candidate.json
node benchmark run rank tests/benchmark/adapter.cjs \
  --target zig-out/bin/lorebin --label candidate --out "$candidate"
node benchmark report website/docs/benchmark/lorebin.json "$candidate" --gate
```

If the scorer or protocol has changed, rerun both builds with the same benchmark.

## Refresh the website

Collect a standard run from a clean version of the application source. Review the raw results first. Run these commands with the same `runs` directory to replace the local table, four run files and [per-history scores](../../website/docs/benchmark/trials.csv).

```sh
node tests/benchmark/compare.cjs docs "$runs"
node tests/benchmark/compare.cjs check
```

The check regrades the archived predictions and compares the generated files with the website. It runs before Pages deployment. The local commands do not publish anything. Keep real agent studies separate. This report covers single-query retrieval and observable state. It makes no claim about model accuracy or the cost of completing engineering tasks.
