# Automatic search gave readers the same answers

**Both engines put the right note first for all four questions. All 32 readers answered completely.** There was no consistent saving in time, tokens or shell calls that we could attribute to Lorebin's ranking. Even identical prompts produced substantial differences.

The [protocol](AUTOMATIC.md) held the question, checkout, model, tools and context limit constant within each pair. The two engines ranked the same 24 Markdown files. A common renderer supplied up to three notes in 2,400 bytes. Both groups could search the files again with ordinary shell commands.

## What reached the model

The full target paragraph reached the model in every session. Both engines used the same number of bytes for each question. Only secondary results differed.

| Question | Bytes per engine | Difference in the supplied context |
| --- | ---: | --- |
| Retry | 2,400 | The second and third notes changed places. The last note was clipped. |
| Receipts | 2,043 | One secondary note changed. The other moved between second and third. |
| Latency | 2,400 | The entire prompt was identical. |
| Rollout | 2,400 | The entire prompt was identical. |

The [reader data](automatic.csv) includes the ranked IDs and a hash of each prompt. Four questions crossed with two models and two conditions for log access give 16 pairs. Only four distinct retrieval queries were involved.

## Where the timing difference came from

| Prompt comparison | Engine | Complete | Reader seconds | Shell calls | Total tokens | Uncached input |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Identical | Markdown BM25 | 8/8 | 196.2 | 35 | 415,152 | 94,377 |
| Identical | Lorebin | 8/8 | 165.9 | 32 | 401,892 | 100,897 |
| Different | Markdown BM25 | 8/8 | 178.8 | 32 | 402,185 | 104,612 |
| Different | Lorebin | 8/8 | 190.8 | 28 | 431,373 | 112,861 |
| All | Markdown BM25 | 16/16 | 375.0 | 67 | 817,337 | 198,989 |
| All | Lorebin | 16/16 | 356.8 | 60 | 833,265 | 213,758 |

Across all sessions the Lorebin group took 4.9% less time and used 10.4% fewer shell calls. It used 1.9% more total tokens and 7.4% more uncached input. Each group used fewer tokens in eight pairs.

**The entire apparent speed advantage arose in the controls.** Among the eight pairs with identical prompts, the sessions labeled Lorebin finished first in seven and saved 30.2 seconds in total. Neither the engine label nor any engine-specific output reached those readers. The mean absolute gap was 4.25 seconds and 5,938 tokens per pair. For example, runs 31 and 32 used the same model, prompt, source and two shell calls each. They took 32.1 and 20.1 seconds.

In the eight pairs where ranking changed the prompt, the Lorebin group took 12.0 seconds longer in total and used 29,188 more tokens. It finished faster in three pairs and used fewer tokens in three. It used fewer shell calls in three pairs, tied in four and used more in one. The average absolute gaps of 3.25 seconds and 3,985 tokens were smaller than the control gaps. These two questions differ from the control questions. The comparison does not establish that either ranking is faster.

## What the readers did

Every reader with logs calculated results from them. Every reader without logs recovered the requested measurements from saved evidence. The review found no unsupported measurements, outside evidence, timeouts or edited inputs. One reviewer assessed randomized answers against the [rubric](rubric.tsv) and the independently calculated values before comparing costs. Each pairing ran once.

The model affected how the readers worked. Across both search methods and both log conditions, Astra used 31 shell calls and Sol used 96. A single shell call could run several commands. The session totals include cached input once. They sum elapsed times across readers that sometimes ran concurrently. Retrieval ran ahead of the sessions, so these numbers cannot compare engine latency or establish billing differences.

The [earlier study](RESULTS.md) compared manually opened Markdown with automatic retrieval plus a separate CLI. The two groups had different ways to access evidence. Here both groups received the same automatic help and fallback tools. The earlier speed difference cannot be credited to ranking on this evidence.

## Ranking on a second corpus

The [offline results](fixed.csv) cover 32 project records and the [existing text queries](../../ranking/queries.tsv). Both engines received just the query text. We removed file hints and excluded file-only queries. No project records went to the model accounts.

| Engine | First | In first three | Correctly empty |
| --- | ---: | ---: | ---: |
| Markdown BM25 | 15/18 | 16/18 | 1/1 |
| Lorebin | 16/18 | 16/18 | 1/1 |

For `avoid hashing cache hits`, Lorebin placed the expected record first and BM25 placed it second. Both missed `matched word missing from short excerpt` and `show newest tasks first` in the top three. This small, previously used fixture measures ranking against one designated record per positive query. It does not show whether a reader would solve the task.

## What to test next

Both engines had a clear target containing the answer. To test a different capability, keep the documents fixed and change whether the old recommendation still applies. Measure whether a reader can explain the historical observation, choose the current policy and identify which check needs repeating.

The protocol was frozen at `56819d6`. The run used Zig 0.17.1, Node.js 26.13.1 with SQLite 3.54.1 and Codex CLI 0.178.0 on macOS. The synthetic worker's Git head was `a82c5cc285b0e2e30f51b6584f20592e684fe491`. The reader manifest digest was `4e41f57d11cbd51fd84165f62f77216ea243beeef7ecbe518534c7fc4a7675f1`.

To reproduce the comparisons from the recorded data without a model account, run both summaries.

```sh
node tests/agents/handoff/compare.cjs summary tests/agents/handoff/automatic.csv
node tests/agents/handoff/compare.cjs fixed tests/agents/handoff/fixed.csv
```
