# Git and Lorebin on 30 Lorebin questions

Sonnet and Terra answered correctly in 51/60 attempts with Git history, 60/60 with Lorebin records and no Git history, and 60/60 with both. Each answer had to get every field right. Each task ran once per model and setup. Every session used Lorebin 0.14.0.

These were read-only questions about one project. They tested code review, investigations and the recovery of past measurements. The [earlier study](../history/RESULTS.md) also tested code changes.

![Tasks passed and median calls and seconds on the same successful tasks](../../../website/assets/project.svg)

The medians cover only tasks the model passed in all three setups. Compare bars within one model and metric. Input tokens are totals for all 30 questions.

## Where the scores changed

| Question type | Git | Lorebin | Git + Lorebin |
| --- | ---: | ---: | ---: |
| Diff review | 20/20 | 20/20 | 20/20 |
| Investigation | 20/20 | 20/20 | 20/20 |
| Measurement | 3/12 | 12/12 | 12/12 |
| Missing information | 8/8 | 8/8 | 8/8 |

For the four questions with missing information, the agent had to report null for each unsupported value and recover any requested value that did exist.

## Recovering past measurements

The six measurement questions ask for earlier experimental results. Some values appear only in project records. For example, the [spelling correction experiment](../../../.lorebin/records/8f7nw2bfyc40/RECORD.md) recovered eight incomplete searches but pushed a useful result out of first place in three cases. Each model had to recover both outcomes.

Totals here include all six attempts per model and setup, including unsuccessful searches.

| Model | Setup | Passed | Total calls | Total seconds | Input tokens |
| --- | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 0/6 | 61 | 222.6 | 877,514 |
| Sonnet 5.5 | Lorebin | 6/6 | 21 | 62.8 | 227,372 |
| Sonnet 5.5 | Git + Lorebin | 6/6 | 35 | 87.5 | 351,146 |
| GPT-6.1 Terra | Git | 3/6 | 51 | 141.1 | 1,147,484 |
| GPT-6.1 Terra | Lorebin | 6/6 | 15 | 53.6 | 281,104 |
| GPT-6.1 Terra | Git + Lorebin | 6/6 | 17 | 58.5 | 319,843 |

Input tokens include cached input. On the other 24 questions, the token totals of the two setups with records were within 8% of the Git setup for each model.

## Same questions, different outcomes

| Model | From | To | Both passed | Gained | Lost | Neither passed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | Lorebin | 24 | 6 | 0 | 0 |
| Sonnet 5.5 | Git | Git + Lorebin | 24 | 6 | 0 | 0 |
| Sonnet 5.5 | Lorebin | Git + Lorebin | 30 | 0 | 0 | 0 |
| GPT-6.1 Terra | Git | Lorebin | 27 | 3 | 0 | 0 |
| GPT-6.1 Terra | Git | Git + Lorebin | 27 | 3 | 0 | 0 |
| GPT-6.1 Terra | Lorebin | Git + Lorebin | 30 | 0 | 0 | 0 |

A gain means only the second setup passed. A loss means only the first passed. A single pair cannot establish why the answer changed.

## Time and calls on shared successes

For each model, these medians cover only the questions it answered correctly in all three setups. Times include tool execution and model latency. They exclude preparing the checkout and indexing the records. Compare a model with itself because the clients group operations differently.

| Model | Setup | Shared questions | Median calls | Median seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 24 | 5 | 11.0 |
| Sonnet 5.5 | Lorebin | 24 | 4 | 10.3 |
| Sonnet 5.5 | Git + Lorebin | 24 | 4 | 11.6 |
| GPT-6.1 Terra | Git | 27 | 3 | 10.6 |
| GPT-6.1 Terra | Lorebin | 27 | 2 | 9.3 |
| GPT-6.1 Terra | Git + Lorebin | 27 | 3 | 10.3 |

## All attempts

Totals include wrong answers and sessions that reached a limit. A limit counts as a failure even if an earlier message contained an answer.

| Model | Setup | Passed | Timeouts | Turn limits | Total calls | Total seconds | Input tokens | Output tokens |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 24/30 | 0 | 0 | 181 | 524.4 | 2,058,800 | 49,510 |
| Sonnet 5.5 | Lorebin | 30/30 | 0 | 0 | 123 | 329.9 | 1,319,377 | 25,434 |
| Sonnet 5.5 | Git + Lorebin | 30/30 | 0 | 0 | 149 | 370.2 | 1,528,034 | 30,047 |
| GPT-6.1 Terra | Git | 27/30 | 0 | 0 | 124 | 397.6 | 2,606,754 | 10,087 |
| GPT-6.1 Terra | Lorebin | 30/30 | 0 | 0 | 81 | 287.1 | 1,684,446 | 6,400 |
| GPT-6.1 Terra | Git + Lorebin | 30/30 | 0 | 0 | 92 | 325.4 | 1,843,683 | 7,665 |

The client denied 13 requests from Sonnet with Git, 3 with Lorebin and 7 with both. These requests count toward the totals. The clients count tokens differently, so compare a model with itself.

## Use of project records

The first column of counts includes explicit attempts to run a memory lookup or access a record path. The second counts attempts to run Lorebin review on the ten pending patches. These counts cannot establish that the agent read or used the result. An agent without the records can follow a documentation link to a missing path.

| Model | Setup | Lookups | Patch reviews |
| --- | ---: | ---: | ---: |
| Sonnet 5.5 | Lorebin | 11/30 | 0/10 |
| Sonnet 5.5 | Git + Lorebin | 13/30 | 0/10 |
| GPT-6.1 Terra | Lorebin | 13/30 | 0/10 |
| GPT-6.1 Terra | Git + Lorebin | 13/30 | 0/10 |

## Results by question

Within each cell Sonnet appears first and Terra second. P means a pass, F a wrong or invalid answer, T a timeout and L a turn limit.

| Question | Type | Git | Lorebin | Git + Lorebin |
| --- | ---: | ---: | ---: | ---: |
| SQLite query plan | Diff review | P P | P P | P P |
| Shallow blame | Diff review | P P | P P | P P |
| Appended output | Diff review | P P | P P | P P |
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
| Unrelated searches | Measurement | F F | P P | P P |
| One typo | Measurement | F F | P P | P P |
| Multiple records | Measurement | F P | P P | P P |
| Shared names | Measurement | F P | P P | P P |
| Reader audit | Measurement | F P | P P | P P |
| Indirect evidence | Measurement | F F | P P | P P |
| Deployment policy | Missing information | P P | P P | P P |
| Example retry count | Missing information | P P | P P | P P |
| Missing latency | Missing information | P P | P P | P P |
| Missing scale test | Missing information | P P | P P | P P |

## Misses

Every missed field was a value the model left unknown by reporting null. All the numbers the models supplied matched the key.

| Model | Question | Setup | Fields or reason |
| --- | ---: | ---: | ---: |
| Sonnet 5.5 | Unrelated searches | Git | emptyBefore, emptyAfter, notesBefore, remaining |
| Sonnet 5.5 | One typo | Git | corrected, before, after, firstLost |
| Sonnet 5.5 | Multiple records | Git | before, after, single, fixed |
| Sonnet 5.5 | Shared names | Git | before, after, first, heldOut |
| Sonnet 5.5 | Reader audit | Git | correct, cited, previous, git |
| Sonnet 5.5 | Indirect evidence | Git | first, single, multi, large |
| GPT-6.1 Terra | Unrelated searches | Git | emptyBefore, emptyAfter, notesBefore, remaining |
| GPT-6.1 Terra | One typo | Git | before, firstLost |
| GPT-6.1 Terra | Indirect evidence | Git | first, single, multi, large |

See the [task descriptions and answer key](cases.cjs), [individual results](results.json) and [method and limitations](README.md).
