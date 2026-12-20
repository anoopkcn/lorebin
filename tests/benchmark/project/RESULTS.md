# Git and Lorebin on 30 Lorebin questions

Sonnet and Terra answered correctly in 52/60 attempts with Git history, 58/60 with Lorebin records and no Git history, and 60/60 with both. Each answer had to get every field right. Each task ran once per model and setup. The [build used in every session](README.md#limits-of-this-comparison) reported `lorebin 0.14.3`.

These were read-only questions about one project. They tested code review, investigations and the recovery of past measurements. The [earlier study](../history/RESULTS.md) also tested code changes.

![Tasks passed, median tool calls, median seconds and input tokens by model and setup](../../../website/assets/project.svg)

The medians cover only tasks the model passed in all three setups. Compare bars within one model and metric. Input tokens are totals for all 30 questions.

## Where the scores changed

| Question type | Git | Lorebin | Git + Lorebin |
| --- | ---: | ---: | ---: |
| Diff review | 20/20 | 19/20 | 20/20 |
| Investigation | 20/20 | 20/20 | 20/20 |
| Measurement | 5/12 | 11/12 | 12/12 |
| Missing information | 7/8 | 8/8 | 8/8 |

For the four questions with missing information, the agent had to report null for each unsupported value and recover any requested value that did exist.

## Recovering past measurements

The six measurement questions ask for earlier experimental results. Some values appear only in project records. For example, the [spelling correction experiment](../../../.lorebin/records/8f7nw2bfyc40/RECORD.md) recovered eight incomplete searches but pushed a useful result out of first place in three cases. Each model had to recover both outcomes.

Totals here include all six attempts per model and setup, including unsuccessful searches.

| Model | Setup | Passed | Total calls | Total seconds | Input tokens |
| --- | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 2/6 | 65 | 282.2 | 1,059,626 |
| Sonnet 5.5 | Lorebin | 6/6 | 24 | 76.4 | 258,801 |
| Sonnet 5.5 | Git + Lorebin | 6/6 | 22 | 77.5 | 244,031 |
| GPT-6.1 Terra | Git | 3/6 | 61 | 160.8 | 1,335,901 |
| GPT-6.1 Terra | Lorebin | 5/6 | 18 | 56.0 | 318,691 |
| GPT-6.1 Terra | Git + Lorebin | 6/6 | 17 | 59.6 | 314,856 |

Input tokens include cached input. On the other 24 questions, the token totals of the two setups with records were within 10% of the Git setup for each model.

## Same questions, different outcomes

| Model | From | To | Both passed | Gained | Lost | Neither passed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | Lorebin | 24 | 5 | 1 | 0 |
| Sonnet 5.5 | Git | Git + Lorebin | 25 | 5 | 0 | 0 |
| Sonnet 5.5 | Lorebin | Git + Lorebin | 29 | 1 | 0 | 0 |
| GPT-6.1 Terra | Git | Lorebin | 26 | 3 | 1 | 0 |
| GPT-6.1 Terra | Git | Git + Lorebin | 27 | 3 | 0 | 0 |
| GPT-6.1 Terra | Lorebin | Git + Lorebin | 29 | 1 | 0 | 0 |

A gain means only the second setup passed. A loss means only the first passed. A single pair cannot establish why the answer changed.

## Time and calls on shared successes

For each model, these medians cover only the questions it answered correctly in all three setups. Times include tool execution and model latency. They exclude preparing the checkout and indexing the records. Compare a model with itself because the clients group operations differently.

| Model | Setup | Shared questions | Median calls | Median seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 24 | 4.5 | 12.9 |
| Sonnet 5.5 | Lorebin | 24 | 4 | 11.6 |
| Sonnet 5.5 | Git + Lorebin | 24 | 3 | 9.9 |
| GPT-6.1 Terra | Git | 26 | 3 | 9.9 |
| GPT-6.1 Terra | Lorebin | 26 | 2 | 8.4 |
| GPT-6.1 Terra | Git + Lorebin | 26 | 3 | 10.3 |

## All attempts

Totals include wrong answers and sessions that reached a limit. A limit counts as a failure even if an earlier message contained an answer.

| Model | Setup | Passed | Timeouts | Turn limits | Total calls | Total seconds | Input tokens | Output tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 25/30 | 0 | 0 | 184 | 619.6 | 2,226,125 | 54,387 |
| Sonnet 5.5 | Lorebin | 29/30 | 0 | 0 | 134 | 408.3 | 1,458,549 | 28,368 |
| Sonnet 5.5 | Git + Lorebin | 30/30 | 0 | 0 | 126 | 378.3 | 1,298,476 | 24,016 |
| GPT-6.1 Terra | Git | 27/30 | 0 | 0 | 135 | 408.5 | 2,807,087 | 10,231 |
| GPT-6.1 Terra | Lorebin | 29/30 | 0 | 0 | 80 | 274.9 | 1,667,401 | 6,351 |
| GPT-6.1 Terra | Git + Lorebin | 30/30 | 0 | 0 | 90 | 312.5 | 1,801,711 | 7,192 |

The client denied 13 requests from Sonnet with Git, 4 with Lorebin and 4 with both. These requests count toward the totals. The clients count tokens differently, so compare a model with itself.

## Use of project records

The first column of counts includes explicit attempts to run a memory lookup or access a record path. The second counts attempts to run Lorebin review on the ten pending patches. These counts cannot establish that the agent read or used the result. An agent without the records can follow a documentation link to a missing path.

| Model | Setup | Lookups | Patch reviews |
| --- | ---: | ---: | ---: |
| Sonnet 5.5 | Lorebin | 12/30 | 1/10 |
| Sonnet 5.5 | Git + Lorebin | 15/30 | 0/10 |
| GPT-6.1 Terra | Lorebin | 12/30 | 0/10 |
| GPT-6.1 Terra | Git + Lorebin | 12/30 | 0/10 |

## Results by question

Within each cell Sonnet appears first and Terra second. P means a pass, F a wrong or invalid answer, T a timeout and L a turn limit.

| Question | Type | Git | Lorebin | Git + Lorebin |
| --- | ---: | ---: | ---: | ---: |
| SQLite query plan | Diff review | P P | P P | P P |
| Shallow blame | Diff review | P P | P P | P P |
| Appended output | Diff review | P P | F P | P P |
| Word proximity | Diff review | P P | P P | P P |
| Ignored files | Diff review | P P | P P | P P |
| Timestamp headers | Diff review | P P | P P | P P |
| Cache stamps | Diff review | P P | P P | P P |
| Verification inputs | Diff review | P P | P P | P P |
| Spelling correction | Diff review | P P | P P | P P |
| Identifier limit | Diff review | P P | P P | P P |
| Checkout selection | Investigation | P P | P P | P P |
| Independent forks | Investigation | P P | P P | P P |
| Interrupted acceptance | Investigation | P P | P P | P P |
| Accept into a record | Investigation | P P | P P | P P |
| Cross-project ranking | Investigation | P P | P P | P P |
| Staged changes | Investigation | P P | P P | P P |
| Recorded Git state | Investigation | P P | P P | P P |
| Weak matches | Investigation | P P | P P | P P |
| Patch limits | Investigation | P P | P P | P P |
| Decision sources | Investigation | P P | P P | P P |
| Unrelated searches | Measurement | P F | P P | P P |
| One typo | Measurement | F F | P P | P P |
| Multiple records | Measurement | P P | P P | P P |
| Shared names | Measurement | F P | P P | P P |
| Reader audit | Measurement | F P | P F | P P |
| Indirect evidence | Measurement | F F | P P | P P |
| Deployment policy | Missing information | P P | P P | P P |
| Example retry count | Missing information | P P | P P | P P |
| Missing latency | Missing information | P P | P P | P P |
| Missing scale test | Missing information | F P | P P | P P |

## Misses

The final column identifies fields that differed from the key or the reason the answer could not be scored.

| Model | Question | Setup | Fields or reason |
| --- | ---: | ---: | ---: |
| Sonnet 5.5 | Appended output | Lorebin | Invalid response |
| Sonnet 5.5 | One typo | Git | corrected, before, after, firstLost |
| Sonnet 5.5 | Shared names | Git | before, after, first, heldOut |
| Sonnet 5.5 | Reader audit | Git | correct, cited, previous, git |
| Sonnet 5.5 | Indirect evidence | Git | first, single, multi, large |
| Sonnet 5.5 | Missing scale test | Git | histories |
| GPT-6.1 Terra | Unrelated searches | Git | emptyBefore, emptyAfter, notesBefore, remaining |
| GPT-6.1 Terra | One typo | Git | before, firstLost |
| GPT-6.1 Terra | Reader audit | Lorebin | correct, cited, previous |
| GPT-6.1 Terra | Indirect evidence | Git | first, single, multi, large |

See the [task descriptions and answer key](cases.cjs), [individual results](results.json) and [method and limitations](README.md).
