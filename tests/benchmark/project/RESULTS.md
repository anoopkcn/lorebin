# Git and project memory on 30 Lorebin questions

Sonnet and Terra answered correctly in 53/60 attempts with Git, 60/60 with Git and Lorebin, and 60/60 with Git, Lorebin and a guide excerpt. Each answer had to get every field right. Each task ran once per model and setup.

These were read-only questions about one project. They tested code review, investigations and the recovery of past measurements. The [earlier study](../history/RESULTS.md) also tested code changes.

![Tasks passed and median calls and seconds on the same successful tasks](../../../website/assets/project.svg)

## Where the scores changed

| Question type | Git | Git + Lorebin | Git + Lorebin + guide |
| --- | ---: | ---: | ---: |
| Diff review | 20/20 | 20/20 | 20/20 |
| Investigation | 20/20 | 20/20 | 20/20 |
| Measurement | 5/12 | 12/12 | 12/12 |
| Missing information | 8/8 | 8/8 | 8/8 |

For the four questions with missing information, the agent had to report null for each unsupported value and recover any requested value that did exist.

## Recovering past measurements

The six measurement questions ask for earlier experimental results. Some values appear only in project records. For example, the [spelling correction experiment](../../../.lorebin/records/8f7nw2bfyc40/RECORD.md) recovered eight incomplete searches but pushed a useful result out of first place in three cases. Each model had to recover both outcomes.

Totals here include all six attempts per model and setup, including unsuccessful searches.

| Model | Setup | Passed | Total calls | Total seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 1/6 | 72 | 183.0 |
| Sonnet 5.5 | Git + Lorebin | 6/6 | 26 | 71.7 |
| Sonnet 5.5 | Git + Lorebin + guide | 6/6 | 27 | 79.0 |
| GPT-6.1 Terra | Git | 4/6 | 58 | 175.3 |
| GPT-6.1 Terra | Git + Lorebin | 6/6 | 16 | 52.4 |
| GPT-6.1 Terra | Git + Lorebin + guide | 6/6 | 21 | 76.7 |

## Same questions, different outcomes

| Model | From | To | Both passed | Gained | Lost | Neither passed |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | Git + Lorebin | 25 | 5 | 0 | 0 |
| Sonnet 5.5 | Git + Lorebin | Git + Lorebin + guide | 30 | 0 | 0 | 0 |
| Sonnet 5.5 | Git | Git + Lorebin + guide | 25 | 5 | 0 | 0 |
| GPT-6.1 Terra | Git | Git + Lorebin | 28 | 2 | 0 | 0 |
| GPT-6.1 Terra | Git + Lorebin | Git + Lorebin + guide | 30 | 0 | 0 | 0 |
| GPT-6.1 Terra | Git | Git + Lorebin + guide | 28 | 2 | 0 | 0 |

A gain means only the second setup passed. A loss means only the first passed. A single pair cannot establish why the answer changed.

## Time and calls on shared successes

For each model, these medians cover only the questions it answered correctly in all three setups. Times include tool execution and model latency. They exclude preparing the checkout and indexing the records. Compare a model with itself because the clients group operations differently.

| Model | Setup | Shared questions | Median calls | Median seconds |
| --- | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 25 | 4 | 10.8 |
| Sonnet 5.5 | Git + Lorebin | 25 | 4 | 11.4 |
| Sonnet 5.5 | Git + Lorebin + guide | 25 | 4 | 10.4 |
| GPT-6.1 Terra | Git | 28 | 3 | 9.4 |
| GPT-6.1 Terra | Git + Lorebin | 28 | 3 | 8.9 |
| GPT-6.1 Terra | Git + Lorebin + guide | 28 | 3 | 12.2 |

## All attempts

Totals include wrong answers and sessions that reached a limit. A limit counts as a failure even if an earlier message contained an answer.

| Model | Setup | Passed | Timeouts | Turn limits | Total calls | Total seconds |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Sonnet 5.5 | Git | 25/30 | 0 | 0 | 204 | 503.6 |
| Sonnet 5.5 | Git + Lorebin | 30/30 | 0 | 0 | 131 | 351.3 |
| Sonnet 5.5 | Git + Lorebin + guide | 30/30 | 0 | 0 | 129 | 401.9 |
| GPT-6.1 Terra | Git | 28/30 | 0 | 0 | 130 | 399.9 |
| GPT-6.1 Terra | Git + Lorebin | 30/30 | 0 | 0 | 90 | 287.2 |
| GPT-6.1 Terra | Git + Lorebin + guide | 30/30 | 0 | 0 | 105 | 359.0 |

The client denied 19 requests from Sonnet with Git, 3 with Lorebin and 4 with the guide. These requests count toward the totals.

## Use of project records

The first column of counts includes explicit attempts to run a memory lookup or access a record path. The second counts attempts to run Lorebin review on the ten pending patches. These counts cannot establish that the agent read or used the result. A Git-only agent can follow a documentation link to a missing path.

| Model | Setup | Lookups | Patch reviews |
| --- | ---: | ---: | ---: |
| Sonnet 5.5 | Git + Lorebin | 14/30 | 0/10 |
| Sonnet 5.5 | Git + Lorebin + guide | 30/30 | 4/10 |
| GPT-6.1 Terra | Git + Lorebin | 11/30 | 0/10 |
| GPT-6.1 Terra | Git + Lorebin + guide | 30/30 | 10/10 |

## Results by question

Within each cell Sonnet appears first and Terra second. P means a pass, F a wrong or invalid answer, T a timeout and L a turn limit.

| Question | Type | Git | Git + Lorebin | Git + Lorebin + guide |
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
| Unrelated searches | Measurement | F P | P P | P P |
| One typo | Measurement | F F | P P | P P |
| Multiple records | Measurement | P P | P P | P P |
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
| Sonnet 5.5 | Shared names | Git | before, after, first, heldOut |
| Sonnet 5.5 | Reader audit | Git | correct, cited, previous, git |
| Sonnet 5.5 | Indirect evidence | Git | first, single, multi, large |
| GPT-6.1 Terra | One typo | Git | before, firstLost |
| GPT-6.1 Terra | Indirect evidence | Git | first, single, multi, large |

See the [task descriptions and answer key](cases.cjs), [individual results](results.json) and [method and limitations](README.md).
