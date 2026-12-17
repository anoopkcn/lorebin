# How Lorebin affected answer quality, token use and time in 112 trials across seven models

- TYPE: finding
- CREATED: 2026-12-16T14:33:59.305Z
- UPDATED: 2026-12-16T22:30:02.255Z
- TAGS: benchmark
- FILES: website/docs/agent-trials.csv
- FILES: tests/agents/README.md
- FILES: website/docs/index.html
- SOURCE: th278zemf0yr
- SLUG: lorebin-agent-benchmark

## Findings

Agents passed 51 of 56 trials with a relevant Lorebin record and 20 of 56 with Git alone. All seven models passed more often with the record. Six used fewer tokens and five had a shorter median response time. Fable used 27.1% more tokens, and both Fable and Astra took longer at the median.

The largest difference came from diagnosing a slow search. Agents passed 23 of 28 trials with Lorebin and none with Git alone. The saved investigation showed that listing 10,000 records took 220 ms and repeating the search took 228 ms. This gave agents a reason to measure the file reads shared by both commands before tuning SQLite. On the ignored-file handoff, agents passed 28 of 28 trials with Lorebin and 20 of 28 with Git alone.

## Results by model

Each cell shows Git only -> with Lorebin. Each model ran eight trials per setup. The token change is relative to Git only.

| Model | Passed | Total tokens | Token change | Median seconds | Tool calls |
|---|---|---|---|---|---|
| Claude Sonnet 5.5 | 4 -> 6 | 322,615 -> 198,876 | -38.4% | 19.8 -> 15.9 | 47 -> 33 |
| Claude Opus 5.5 | 4 -> 8 | 586,509 -> 456,806 | -22.1% | 38.3 -> 33.9 | 60 -> 49 |
| Claude Fable 5.2 | 4 -> 6 | 458,164 -> 582,221 | +27.1% | 51.6 -> 54.3 | 60 -> 57 |
| GPT-6.3 Astra | 4 -> 8 | 633,675 -> 522,414 | -17.6% | 29.0 -> 30.3 | 32 -> 25 |
| GPT-6.2 Sol | 0 -> 8 | 780,290 -> 678,211 | -13.1% | 29.7 -> 28.0 | 63 -> 54 |
| Blablador `alias-large` | 4 -> 8 | 425,187 -> 312,821 | -26.4% | 79.6 -> 70.4 | 73 -> 52 |
| Blablador `alias-huge` | 0 -> 7 | 106,260 -> 96,635 | -9.1% | 347.0 -> 246.4 | 69 -> 51 |

Four Git-only sessions and one Lorebin session hit the six-minute limit on `alias-huge`. They count as failures and contribute to elapsed time and tool calls. The interrupted requests lacked final usage reports, so the token totals for that model cover only three complete pairs. All other models have eight complete pairs. Tokens include cached input and output.

Median time includes unsuccessful attempts. For a comparison of time to a passing answer, Fable passed all four handoff pairs and its median fell from 64.6 to 54.6 seconds with Lorebin. No search pair had two passing answers.

## How to repeat the comparison

Follow the [read-only benchmark procedure](/tests/agents/README.md#repeat-the-read-only-comparison) and compare the [individual trials](/website/docs/agent-trials.csv). Each model tried each question four times per setup in fresh sessions. Both setups included identical source, tests and filtered Git history. The Lorebin setup also included the first full record returned for the starting source line. Both questions had relevant records, so these results measure the value of supplying known evidence. They cannot establish how often an agent finds a useful record on its own.

Claude Code and Codex requested medium effort. Pi used Blablador defaults. At the time of the trials, `alias-large` pointed to Qwen3.8-Flash-Next-NVFP4 and `alias-huge` to MiMo-V2.6-Pro-RL. Compare each model with itself because the clients differ in tools and token accounting.
