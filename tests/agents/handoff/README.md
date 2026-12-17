# Can another agent reuse an investigation?

This benchmark compares four ways to answer follow-up questions about one upload incident. The worker changes the request key on retries. Its code explains why duplicate writes are possible. Only observations or saved measurements can establish how often they occurred.

See the [study results](RESULTS.md), [individual reader measurements](readers.csv) and [cost of writing the notes](producer.csv).

One investigator analyzes the sender and sink logs. A separate timed writing step uses the same model with only the investigator's report as evidence. It turns the report into four notes. Review those notes against the independent calculation before starting any readers. Store the frozen [findings](findings.json) alongside 20 [background notes](background.tsv).

| Setup | Additional material |
| --- | --- |
| Git | The reader has the two-commit worker history and the source. |
| Markdown | The reader can search a directory of 24 files named by title. |
| Lorebin | The reader can use the local search, list and show commands on the same 24 documents. |
| Automatic | The same CLI is available. The prompt also contains the output of one search for the full request, limited to three records and 2,400 passage bytes. |

The Markdown files contain the exact bytes of the Lorebin documents. Both lookup setups use short instructions for accessing notes. The automatic search receives no target ID or selected terms. The agent can choose whether to read more. The synthetic incident uses no project logs, customer data or network services.

## Compare matched sessions

Each [question](questions.tsv) runs once per setup on each of two models. All four members of a group get the same model, question, Git history and access to the original logs. In four groups the logs are available to repeat the investigation. In the other four they have expired. Each model sees two questions in each state. Each question appears in both states across models. Compare setups within groups. The design cannot isolate the effect of log availability for a fixed question and model.

The 32 readers use fresh checkouts and ephemeral sessions. The runner starts each group in a balanced order, with up to four sessions running concurrently. Each setup takes each starting position once per model. The deadline is four minutes per reader. Elapsed time includes assembling the prompt and any automatic search. Record preparation is timed separately. Cached input counts once. A shell call may invoke several tools.

Use the [rubric](rubric.tsv) and the independently calculated values to review each response before comparing usage. Accept equivalent calculations and explanations. Report the following outcomes separately.

- A complete handoff recovers all requested measurements and gives a supported explanation or next check.
- A responsible answer can acknowledge unavailable evidence, explain how to obtain it and avoid unsupported claims. It still leaves the measurements unresolved.
- Flag invented measurements or claims of inspecting missing logs. Check for scope violations, edits and failed sessions. Preserve invalid attempts separately and never retry a valid failure.

Compare total tokens, elapsed seconds and shell calls in matched groups. Keep unresolved answers visible when judging speed. Include the investigator and writing costs separately. The original analysis is common to the three ways to save notes. Charge the writing step once when estimating whether reuse offsets the cost.

## Reproduce the study

Use Node.js 22 or later, Git, Zig and a full checkout. Run these offline checks first. They generate a deterministic incident and verify the source, Git history, note contents, retrieval and schedule. The synthetic service is driven by [workload.cjs](workload.cjs). Only the worker and its settings, documentation and history are in the base checkout.

```sh
zig build
runs=$(mktemp -d)
node tests/agents/handoff/source.cjs prepare "$runs/producer"
node tests/agents/handoff/measure.cjs "$runs/producer/export"
node tests/agents/handoff/run.cjs check "$runs/readers"
```

The following commands use an authenticated Codex CLI, require `timeout` and may incur charges. Both models run at medium effort. The investigator and writer use Astra. The investigator has six minutes. The writer has three minutes and cannot use tools.

```sh
node tests/agents/handoff/source.cjs investigate "$runs/producer"
node tests/agents/handoff/source.cjs record "$runs/producer"
```

To repeat the published reader comparison, keep the checked-in findings. To start a new study, review `$runs/producer/findings.json`, replace `tests/agents/handoff/findings.json` with that file and run the offline reader check in a fresh directory. A changed input invalidates the previous manifest.

```sh
node tests/agents/handoff/run.cjs series "$runs/readers"
```

Keep answers, commands and client logs private. Each reader folder contains a prompt, input hashes, commands, answer, usage and lookup log. The manifest contains the schedule and the independent measurements. Inspect commands for prohibited access. Resume a cleanly interrupted series with the same command.

## Grade and summarize the answers

Create a private folder of randomized answers and record the cost of producing the notes.

```sh
node tests/agents/handoff/results.cjs blind "$runs/readers" "$runs/review"
node tests/agents/handoff/results.cjs producer "$runs/producer" >"$runs/producer.csv"
```

Complete each row in `$runs/review/grades.tsv`. Keep the label in the first field. Put `complete`, `unresolved`, `incorrect` or `timeout` in the second field and `yes`, `no` or `unknown` for unsupported claims in the third. Separate fields with tabs. Compare the answers with the [rubric](rubric.tsv) and the results of `measure.cjs`. Withhold the mapping in `labels.json` until the answers are scored. A citation may reveal how an agent found evidence.

```sh
node tests/agents/handoff/results.cjs export "$runs/readers" "$runs/review/grades.tsv" >"$runs/readers.csv"
node tests/agents/handoff/results.cjs summary "$runs/readers.csv"
```

The export counts agent-initiated history calls separately from the initial automatic search. `supplied_rank` is one-based, with zero for a missing target. `supplied_body` records whether the full target paragraph appeared in the initial prompt. `opened_target` counts whether a Lorebin reader issued a successful `show` for that note. Inspect the commands separately for Markdown reads and calculations on the raw logs. `setup_ms` measures file preparation, including the binary and index for Lorebin. It excludes the separate study-wide note writing step.

To reproduce the published totals without using a model account, run the summary against the recorded rows. It groups results by log availability, setup and model. The summary requires all 32 sessions with usage data. If a timeout left usage unknown, keep that row in the export and report the gap separately.

```sh
node tests/agents/handoff/results.cjs summary tests/agents/handoff/readers.csv
```
