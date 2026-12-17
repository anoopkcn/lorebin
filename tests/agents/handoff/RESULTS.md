# What survived an investigation handoff?

**All 24 readers with notes recovered the measurements. Plain Markdown worked as well as Lorebin for correctness.** Automatic retrieval took less time than Markdown in seven of eight matched comparisons. Its token advantage depended heavily on one costly Markdown session.

One agent investigated a simulated upload incident. A second timed step turned its report into four notes. Fresh readers then answered questions about retries, duplicate writes, latency and the canary rollout. Each group of four used the same question, model and access to the raw logs. The three setups with notes had the same 24 documents, including 20 background notes.

## What the readers recovered

With the original logs available, all 16 readers answered completely. Their commands show that all 16 performed calculations on the raw logs, including those given the relevant note in the prompt. Supplying the answer did not eliminate verification.

When the raw logs had expired, all 12 readers with notes answered completely. The four readers with only Git explained what they could establish and what remained unknown. None invented measurements. For example, the worker changes the request key on each attempt. That explains a possible duplicate write after a timeout. The source cannot tell a reader that 103 uploads in the window produced 108 extra commits, separate from 107 redelivered receipts.

| Original logs | Setup | Complete | Seconds | Shell calls | Total tokens |
| --- | --- | ---: | ---: | ---: | ---: |
| Available | Git | 4/4 | 116.1 | 21 | 296,667 |
| Available | Markdown | 4/4 | 101.6 | 18 | 230,483 |
| Available | Lorebin | 4/4 | 98.7 | 28 | 255,534 |
| Available | Automatic | 4/4 | 90.6 | 17 | 227,961 |
| Expired | Git | 0/4 | 102.2 | 23 | 222,418 |
| Expired | Markdown | 4/4 | 83.0 | 20 | 237,328 |
| Expired | Lorebin | 4/4 | 70.9 | 20 | 209,002 |
| Expired | Automatic | 4/4 | 74.8 | 19 | 196,403 |

The table sums the [32 reader sessions](readers.csv) within each group. Elapsed seconds include prompt preparation and automatic search. Up to four sessions ran concurrently, so the sum differs from wall time. Shell calls can contain multiple commands. Token totals include cached input once.

## What Lorebin added over Markdown

| Setup | Complete | Seconds | Shell calls | Total tokens | Cached input | Uncached input | Output |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Markdown | 8/8 | 184.6 | 38 | 467,811 | 364,961 | 97,139 | 5,711 |
| Lorebin | 8/8 | 169.6 | 48 | 464,536 | 351,063 | 107,972 | 5,501 |
| Automatic | 8/8 | 165.3 | 36 | 424,364 | 322,089 | 96,861 | 5,414 |

Manual Lorebin lookup took 8.2% less total time than Markdown and used 26.3% more shell calls. It saved 0.7% of reported tokens and used fewer tokens in three of eight comparisons.

Automatic retrieval took 10.5% less total time than Markdown. It used 9.3% fewer reported tokens and two fewer shell calls. It used fewer tokens in five of eight comparisons. The relevant note ranked first and its full body reached the prompt in all eight sessions. All eight agents still requested that note with `show`. Automatic readers made 19 additional history calls, compared with 29 for manual Lorebin.

The token comparison is sensitive to how agents read files. In run 22, a Markdown reader printed the contents of all 24 notes to answer the latency question. That pair accounted for 40,016 of the 43,447 tokens saved by automatic retrieval. Leaving that pair out as a sensitivity check reduces the token difference to 0.9%. Automatic retrieval still took 9.4% less time across the other seven pairs. Across all eight, cached input accounted for 42,872 of the 43,447 token difference. The token counts alone cannot determine a monetary saving.

## How the models differed

The pooled token saving came from Astra. Automatic retrieval used fewer tokens than Markdown on all four Astra questions. For Sol it used fewer tokens only on the latency question, where the Markdown reader printed every note.

| Model | Setup | Seconds | Shell calls | Total tokens | Uncached input |
| --- | --- | ---: | ---: | ---: | ---: |
| gpt-6.3-astra | Markdown | 93.7 | 12 | 208,360 | 45,930 |
| gpt-6.3-astra | Automatic | 77.0 | 8 | 164,348 | 38,780 |
| gpt-6.2-sol | Markdown | 91.0 | 26 | 259,451 | 51,209 |
| gpt-6.2-sol | Automatic | 88.3 | 28 | 260,016 | 58,081 |

This breakdown is exploratory. Each model saw two questions with logs and two without. The questions with logs differed between models, so the results could reflect the combination of question and evidence available to each model. Four pairs per model are too few to predict a new workload.

## Did writing the notes pay off?

The [original investigation](producer.csv) used 68,109 tokens, 56.8 seconds and four shell calls. Turning the report into [four notes](findings.json) took another 13,761 tokens and 27.2 seconds. That separate writing session used the same model with the investigator's report as its only evidence. It made no tool calls.

Suppose the investigation had already happened and the team needed four more answers while the logs were still available. All four setups recovered the same facts, so this is the cleanest comparison of repeat work.

| Four answers, including one writing step where applicable | Tokens | Seconds | Shell calls |
| --- | ---: | ---: | ---: |
| Git, repeat the work | 296,667 | 116.1 | 21 |
| Write notes and use Markdown | 244,244 | 128.8 | 18 |
| Write notes and use Lorebin | 269,295 | 125.9 | 28 |
| Write notes and retrieve automatically | 241,722 | 117.8 | 17 |

After writing, automatic retrieval saved 18.5% of reported tokens over repeating the work with Git. It took 1.7 seconds longer in total. If the team also had to commission the initial investigation solely for these four answers, the automatic path would cost 309,831 tokens and 174.6 seconds. That exceeds the four independent Git sessions. When the logs expire, the comparison changes because the Git readers cannot recover the measurements at any cost from this checkout.

Preparing the 24 files from existing text averaged about 1 ms for Markdown. Copying the Lorebin binary, preparing the same records and indexing them averaged about 18 ms per fresh store. Each row with notes includes the same writing cost once. The table excludes setup time and the cost of constructing the synthetic background corpus. The experiment does not compare the effort of maintaining notes over time.

## Limits and next test

This is one synthetic incident with four questions and two models. Each model saw each question once per setup. The original measurements were checked independently against the two generated logs. One reviewer graded randomized answers using the [rubric](rubric.tsv). Citations sometimes revealed the setup. There was no independent second review. All sessions completed within their deadlines and reported usage. The command audit found no outside evidence.

The Markdown notes were available in an explicitly named directory outside the tracked Git history. A repository-wide `rg --files` skipped that directory. An explicit `rg --files notes` returned all 24 files. This setup may differ from a project with tracked notes.

The strongest result is that saved observations preserved otherwise unavailable facts. The timing advantage needs replication. A useful next test would compare automatic Lorebin retrieval with an equally bounded search over the same Markdown files. That comparison would help separate the value of supplying passages in advance from the value of Lorebin's ranking.

The [reader protocol](README.md) was frozen at `8edeb08`. The experiment used Lorebin built from the same source, Zig 0.17.1 and Codex CLI 0.178.0 on macOS. The synthetic worker's Git head was `a82c5cc285b0e2e30f51b6584f20592e684fe491`. The reader manifest digest was `b4c5c8b5b03f83d1a344a0d5e54a7fe490de9cbface292b212d85745fad00413`.
