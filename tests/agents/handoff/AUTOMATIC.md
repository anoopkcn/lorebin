# Does ranking change a handoff?

This follow-up to the [first handoff study](README.md) compares Lorebin search with automatic full-text search over the same Markdown files. Each fresh reader gets the results of one search for the full [question](questions.tsv). Both groups can open the same Markdown files with ordinary shell commands. Neither group sees the engine name or has a special lookup tool.

See the [comparison and conclusions](COMPARISON.md), the [reader measurements](automatic.csv) and the [offline rankings](fixed.csv).

## What changes between readers

Both indexes read the same 24 records. SQLite FTS5 indexes each entire Markdown file as one field with Porter stemming and the Unicode tokenizer. It uses default BM25 ranking with record ID as a tie breaker. The query joins distinct lowercase alphanumeric terms with OR. Lorebin uses local search with the full question. Neither engine gets the answer key, a path hint or a hand-picked query.

A common renderer takes up to three ranked IDs and displays each filename, title and body in order. It clips the combined block at 2,400 bytes including separators. The notes contain only ASCII. This controls the display and tests ranking independently of either engine's snippet formatting. Both engines have the same maximum, and they may use less.

Each pair uses the same model, question, Git history, note files and access to the raw logs. Each of four questions runs on two models, both with logs and after expiry. This gives 16 pairs and 32 readers. The runner alternates which engine goes first. It starts up to four sessions together. The script checks the inputs before and after each reader. The session deadline is four minutes.

## What to compare

Check the rank of the target and whether its entire body appears in the prompt. Count distinct questions for ranking. Repeated sessions do not add independent queries. Compare answers against the [rubric](rubric.tsv) and the independent totals from [measure.cjs](measure.cjs). Grade completeness and flag unsupported claims before opening the mapping or examining costs.

Compare matched differences in elapsed time, shell calls, total tokens, cached and uncached input and output. Count cached input once. Times cover the reader session. Both ranked lists are computed before the sessions. Timings exclude indexing, retrieval and checkout preparation. This study cannot compare search engine speed.

The offline check found identical prompts for latency and rollout. Report these pairs as a control for run-to-run variation. Report the other pairs separately. The retry question changes the order of the last two notes. The receipts question changes one secondary result and its position relative to another. Any performance difference on identical prompts cannot come from ranking.

## Run the offline checks

Use a full checkout, Zig, Git and Node.js with `node:sqlite` and FTS5. The reader check creates a fresh directory, builds the two indexes, simulates the incident and saves the ranked IDs, input hashes, measurements and schedule. A changed protocol or binary requires a fresh check.

```sh
zig build
runs=$(mktemp -d)
node tests/agents/handoff/automatic.cjs check "$runs/readers"
node tests/agents/handoff/measure.cjs "$runs/readers/export"
node tests/agents/handoff/ranking.cjs "$runs/fixed" >"$runs/fixed.csv"
```

The last command separately compares ranking on 32 records from the [fixed search fixture](../../ranking/queries.tsv). It uses the 18 positive text queries and one negative text query. It omits path hints for both engines and excludes file-only queries. Record the first three IDs in order, then compare top-one hits, top-three hits and whether the negative query returned anything. The fixed records stay local. No reader gets these records.

## Run the readers

Only the next command uses the authenticated Codex CLI. It requires `timeout` and may incur charges. It sends the synthetic upload scenario to the two configured models. Use the same command to resume between completed groups. Review a partial or failed trial separately. Keep the original artifacts and never replace a valid result.

```sh
node tests/agents/handoff/automatic.cjs series "$runs/readers"
```

Use the existing [grading instructions](README.md#grade-and-summarize-the-answers) for randomized labels and grades. Keep prompts, answers, commands and client logs private. Check the commands for access outside the scenario.

```sh
node tests/agents/handoff/results.cjs blind "$runs/readers" "$runs/review"
```

Once every row of `grades.tsv` has a grade and an unsupported claim flag, export with the comparison script. The original four-way study has a different CSV format.

```sh
node tests/agents/handoff/compare.cjs export "$runs/readers" "$runs/review/grades.tsv" >"$runs/automatic.csv"
node tests/agents/handoff/compare.cjs summary "$runs/automatic.csv"
node tests/agents/handoff/compare.cjs fixed "$runs/fixed.csv"
```

The export lists the three ranked IDs in order, the one-based target rank with zero for a miss, whether the full target body reached the prompt, and the number of bytes in the retrieved block. The prompt hash identifies exact matches. The artifact hash binds each grade to the original session, including its answer, commands and usage.

The summary requires all 32 rows with usage. Report any missing usage separately and keep the affected sessions in the export. For each subset, `md` represents Markdown with BM25 and `lb` represents Lorebin. The `lower` counts show how often each side had a lower value. The remaining pairs tied. The mean absolute gap averages the size of the difference within each pair, regardless of which side was lower.
