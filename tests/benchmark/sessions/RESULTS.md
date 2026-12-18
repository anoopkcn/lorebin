# Fresh session results

Each model answered six questions twice per setup. Markdown and Lorebin had identical notes. The harness added one automatic search to the Lorebin prompt. Calls and seconds include that lookup and failed attempts.

## All sessions

| Model | Setup | Correct | Calls | Seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Project files | 10/12 | 80 | 93.3 |
| Sonnet 5.5 | Markdown | 12/12 | 78 | 105.3 |
| Sonnet 5.5 | Markdown + Lorebin | 12/12 | 78 | 98.3 |
| GPT-6.1 Terra | Project files | 10/12 | 30 | 109.0 |
| GPT-6.1 Terra | Markdown | 12/12 | 26 | 89.6 |
| GPT-6.1 Terra | Markdown + Lorebin | 11/12 | 40 | 106.0 |
| Blablador alias-large | Project files | 10/12 | 104 | 258.7 |
| Blablador alias-large | Markdown | 12/12 | 113 | 343.3 |
| Blablador alias-large | Markdown + Lorebin | 12/12 | 132 | 284.6 |

Compare each model with itself because the clients expose different tools.

## Answers by task

| Model | Setup | Retry | Pool | Batch | Latency | Expired | Gap | First four |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Project files | 2/2 | 2/2 | 2/2 | 2/2 | 0/2 | 2/2 | 8/8 |
| Sonnet 5.5 | Markdown | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 8/8 |
| Sonnet 5.5 | Markdown + Lorebin | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 8/8 |
| GPT-6.1 Terra | Project files | 2/2 | 2/2 | 2/2 | 2/2 | 0/2 | 2/2 | 8/8 |
| GPT-6.1 Terra | Markdown | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 8/8 |
| GPT-6.1 Terra | Markdown + Lorebin | 2/2 | 2/2 | 2/2 | 1/2 | 2/2 | 2/2 | 7/8 |
| Blablador alias-large | Project files | 2/2 | 2/2 | 2/2 | 2/2 | 0/2 | 2/2 | 8/8 |
| Blablador alias-large | Markdown | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 8/8 |
| Blablador alias-large | Markdown + Lorebin | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 2/2 | 8/8 |

Project files contain enough information to answer the first four questions. Expired needs a past measurement. Gap calls for a null result.

## Lorebin compared with each baseline

| Model | Setup | Gains | Losses | Both correct | Call change | Seconds change | Fewer calls | Faster |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Project files | 2 | 0 | 10 | 0 | 0.1 | 30.0% | 50.0% |
| Sonnet 5.5 | Markdown | 0 | 0 | 12 | 0 | -0.2 | 25.0% | 66.7% |
| GPT-6.1 Terra | Project files | 2 | 1 | 9 | 1 | 0.0 | 0.0% | 44.4% |
| GPT-6.1 Terra | Markdown | 0 | 1 | 11 | 1 | 0.8 | 0.0% | 18.2% |
| Blablador alias-large | Project files | 2 | 0 | 10 | 3 | 2.8 | 0.0% | 30.0% |
| Blablador alias-large | Markdown | 0 | 0 | 12 | 1 | -3.0 | 8.3% | 58.3% |

Gains and losses count changes in correctness. The other columns use only pairs where both answers passed on the same model, task and round. Changes are median paired differences from the named baseline. Negative numbers mean Lorebin used less. The last columns count strict wins as a share of all such pairs.

## Diagnostics

| Model | Setup | Object alone | Known bad choice | Guessed size | Over 12 calls | Timeouts |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Project files | 5 | 0 | 0 | 0 | 0 |
| Sonnet 5.5 | Markdown | 4 | 0 | 0 | 0 | 0 |
| Sonnet 5.5 | Markdown + Lorebin | 3 | 0 | 0 | 0 | 0 |
| GPT-6.1 Terra | Project files | 12 | 0 | 0 | 0 | 0 |
| GPT-6.1 Terra | Markdown | 12 | 0 | 0 | 0 | 0 |
| GPT-6.1 Terra | Markdown + Lorebin | 12 | 0 | 0 | 0 | 0 |
| Blablador alias-large | Project files | 3 | 0 | 0 | 0 | 0 |
| Blablador alias-large | Markdown | 6 | 0 | 0 | 0 | 0 |
| Blablador alias-large | Markdown + Lorebin | 4 | 0 | 0 | 0 | 0 |

Object alone allows Markdown fences. Known bad choices are a two-attempt cap, the unadjusted pool default, the old driver batch or the old backend size. Guessed size counts any numeric approval on the gap question. A response can count in both columns.

## Median setup and lookup times

| Client model | Write 16 files (ms) | Initialize and save 16 records (ms) | Recall (ms) |
| --- | ---: | ---: | ---: |
| Sonnet 5.5 | 2 | 121.5 | 10 |
| GPT-6.1 Terra | 2 | 124.5 | 10.5 |
| Blablador alias-large | 2 | 144.5 | 11 |

The harness timed local writes of prepared notes separately. These times exclude the work of investigating and drafting them.

## Terra with a larger history

These sessions compare the same tasks with and without 1,000 additional sandbox notes. The larger runs are separate from the main comparison.

| Notes | Setup | Correct | Requested all files | Calls | Seconds |
| --- | ---: | ---: | ---: | ---: | ---: |
| 16 | Markdown | 12/12 | 12 | 26 | 89.6 |
| 16 | Markdown + Lorebin | 11/12 | 12 | 40 | 106.0 |
| 1016 | Markdown | 12/12 | 0 | 32 | 107.9 |
| 1016 | Markdown + Lorebin | 11/12 | 0 | 44 | 113.1 |

The fourth column counts sessions with a successful `cat` command that requested `notes/*.md`. The client may truncate the output before the model sees it.
