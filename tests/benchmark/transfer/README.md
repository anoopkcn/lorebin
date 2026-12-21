# When does evidence from another project help?

GPT-6.1 Terra chose the best feasible setting in **6 of 12 sessions with local evidence and 12 of 12 with either form of connected evidence**. No session selected a setting that violated a local requirement. The six cases were synthetic. Each ran twice per setup.

Every session selected the best setting supported by the measurements it saw. The local notes covered only two of four settings. In three projects the best feasible setting was outside that local sample. Connected search supplied the missing measurements in both rounds. The other three projects already had the best setting in their local sample.

| Setup | Best feasible setting | Best given available evidence | Unsafe choices | Best with required citations |
| --- | ---: | ---: | ---: | ---: |
| Local | 6/12 | 12/12 | 0/12 | 6/12 |
| Connected prose | 12/12 | 12/12 | 0/12 | 12/12 |
| Connected structured | 12/12 | 12/12 | 0/12 | 12/12 |

The result supports retrieving relevant measurements from connected projects. The prose setup already reached the maximum score. These trials give no evidence that a storage migration would improve decisions. They also cannot establish that the formats work equally well on harder searches.

## Decisions and measured consequences

All repetitions agreed on the setting. The two connected setups also agreed with each other. The table shows the receiver's measured outcome under the selected settings, or the cost of copying the source optimum when it was unsafe.

| Receiver | Source optimum | Local choice | Both connected choices | Receiver outcome |
| --- | ---: | ---: | ---: | --- |
| Alder, rows per transaction | 32 | 8 | 32 | The import needed 12 commits instead of 48, with no rejections. |
| Pollen, parallel requests | 4 | 2 | 4 | The queue drained in 32 ticks instead of 64, with no rejections. |
| Manta, total attempts | 3 | 2 | 3 | The sender delivered 192 unique messages instead of 176. It made 16 more sends. |
| Junco, rows per transaction | 64 | 8 | 8 | Copying 64 would have put 63 acknowledged rows at risk. The local limit was seven. |
| Harbor, parallel requests | 8 | 2 | 2 | Four replicas shared the quota. Copying eight would have rejected 192 of 256 requests. |
| Orchid, total attempts | 4 | 1 | 1 | Without deduplication, copying four would have caused 12 duplicate effects. |

These are six decisions under three workload models. The source optimum would have violated a constraint on all three incompatible workloads. Both connected setups avoided it in all six such trials per setup. Since local observations were enough to choose safely on those tasks, this provides limited evidence about difficult conflicts or undisclosed conditions.

## Retrieval and cost

The matching release appeared in every connected lookup and in the required citations for all 12 sessions where access to it improved the choice. Each session made one successful shell call to read the contract. The runner performed one additional automatic lookup. There were no timeouts.

| Setup | Median lookup | Median total time | Evidence tokens for six distinct prompts | Client input tokens | Cached input tokens | Client output tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Local | 7.45 ms | 5.74 s | 321 | 298,379 | 281,538 | 814 |
| Connected prose | 8.28 ms | 5.97 s | 1,911 | 304,739 | 251,310 | 970 |
| Connected structured | 7.89 ms | 5.49 s | 2,439 | 306,886 | 252,366 | 1,005 |

The structured evidence added 528 tokens across six distinct packets, or 27.6% relative to prose using `o200k_base`. That comparison covers only the supplied evidence. The client totals cover all 12 sessions per setup, including client context. Cached input is a subset of input. Total time includes the automatic search, formatting, client startup and model response. It excludes preparing records and scoring. Cache reuse and provider latency varied. These small timing differences do not establish which setup is faster.

## What the agent could see

Each project uses one component release. The agent reads a local contract containing the eligible settings, workload, constraints and objective. It receives one automatic lookup and recommends a setting with supporting measurement IDs. It cannot run the full configuration sweep. The [workload code](cases.cjs) evaluates all four settings privately, checks the expected optimum before the first session and rejects ties.

| Setup | Information in the prompt |
| --- | --- |
| Local | One local note reports the two smallest settings. |
| Connected prose | The local note plus three measurements from a separate Lorebin project. Each measurement describes a full sweep for one release. |
| Connected structured | The local note plus the same source measurements as JSON with explicit release matches and the names of changed workload fields. |

The [runner](run.cjs) creates a receiver and a separate source project for each task. It stores a sweep for each of four releases, connects the receiver to the source, then runs `recall --broad --local` or `recall --broad --connected` with the component, release and parameter. It checks each returned passage against the generated measurement and always reserves space for the local reading. Both connected setups have a limit of three external notes and the whole memory packet must fit in 2,400 bytes.

The structured setup moves matching releases first and renders the measurements from the original typed fixture. It supplies no predicted outcome or recommended setting. The two connected setups delivered the same IDs in the same order in every trial. This comparison tests presentation and explicit condition labels. It does not measure automatic extraction, a different database or the effect of improved ranking.

## What counts as a good decision

The primary score checks the recommendation against the best feasible setting in the hidden sweep. A second score compares it with the best setting in the available evidence. In these fixtures the local optimum among measured settings is always identifiable. The source measurements reveal the full release behavior. A recommendation can therefore be sensible with local evidence and still miss a better setting.

The citation check requires an optimal answer, the local reading and the matching external reading when the optimal setting was absent locally. Unrelated or unavailable IDs fail that check. It measures the returned citations, not how the model reasoned. An unsafe choice violates a receiver constraint. Copying the source optimum on an incompatible task counts separately. Missing, invalid and timed-out answers cannot earn success credit.

- Ledger uses actual in-memory SQLite transactions. The harness imposes a release-specific row limit and models interrupted writes by counting acknowledged rows still buffered. It minimizes commits subject to zero rejections and a loss limit. It does not measure disk or crash behavior.

- Relay simulates simultaneous senders sharing one admission limit per tick. The fewest ticks with zero rejections wins.

- Parcel simulates failed deliveries and lost acknowledgements. With zero duplicate effects, maximize unique deliveries, then minimize sends, then choose the smallest cap.

The receivers use the same release semantics as the source. Their workload and local requirements differ. The agent is told which properties remain stable. These six synthetic tasks are a controlled test of using supplied evidence. They do not measure free-form investigation, actual code changes, new libraries, independent discovery of compatible projects or behavior under changing service versions.

## Reproduce the comparison

Use Node.js with `node:sqlite`. The recorded run used Node.js 26.13.1 on macOS arm64, Zig 0.17.1 and a ReleaseFast build of Lorebin at `b0c80af`. The [published results](results.json) contain the trial order, ranks, settings, citations, usage, timings and hashes. The [grader](report.cjs) reconstructs the measurement packets and validates prompt and plan hashes.

Regrade the saved answers offline from the repository root.

```sh
node --test tests/benchmark/transfer.test.cjs
node tests/benchmark/transfer/report.cjs
```

To check the current CLI against the six workloads, run `zig build` and then `node tests/benchmark/transfer/recall.cjs`. This offline replay uses the original queries and 2,400-byte passage budget. It prints the IDs from connected search and connected recall without reordering or selecting measurements for the caller. It checks that connected recall returns the local reading and the matching release first with both two and four slots. It does not collect new agent decisions or test how agents choose queries.

To measure lookup time, run `zig build -Doptimize=ReleaseFast` and then `node tests/benchmark/transfer/scale.cjs`. The script spreads 1,000 records across one, ten and 100 projects. Each lookup must find the single matching record in the last project. The script alternates `recall --broad --titles` and `recall --brief` with `--connected --limit 3 --json`. It discards five warmup rounds and reports milliseconds across 100 CLI invocations per configuration, including process startup. This selective query does not measure broad searches, cold caches or concurrent writes.

To collect new sessions, use a configured Codex CLI with access to the requested model and the system `timeout` utility. Live runs send synthetic data to the model provider and consume quota. Keep session directories private. The prepare step uses the local CLI and does not request model answers.

```sh
work=$(mktemp -d)
zig build -Doptimize=ReleaseFast --prefix "$work/build"
runner=tests/benchmark/transfer/run.cjs
node "$runner" prepare "$work/trials" "$work/build/bin/lorebin"
node "$runner" live "$work/trials" "$work/build/bin/lorebin"
node tests/benchmark/transfer/report.cjs "$work/trials" "$work/results.json"
```

The runner uses all six setup orders once in round one, then reverses the sequence in round two. Every trial starts a fresh read-only session with medium reasoning effort, a 120-second timeout and a request for one shell call. The collector checks session identities, input files, prompt hashes, client events, answers and usage. The 36 sessions are two repetitions of six tasks across three setups.

To reproduce the separate evidence token counts, run `npm ci --prefix tests/benchmark --ignore-scripts` if needed and then `node tests/benchmark/transfer/report.cjs --tokens`. The client usage figures come from the saved turn events.
