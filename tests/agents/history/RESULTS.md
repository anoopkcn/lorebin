# Guided lookup and Git on 24 historical tasks

Guided sessions passed **47 of 48** attempts. Git alone passed **46 of 48**. The only difference was a regression test that assumed a fixed order for tied results. Both implementations passed the private behavior checks. This study gives little evidence that guided lookup improved the solutions. It did show agents repeatedly searching empty stores.

The [96 scored sessions](results-2026-12-17.csv) cover 24 tasks and two models. Each task contributes the mean of its two paired differences. The observed change was **+2.1 percentage points**. Resampling whole tasks 10,000 times with seed 20261217 gave a middle 95% range of 0 to +6.25 points. That range describes sensitivity to this task mix. Only one task contributed a nonzero difference, and the tasks were deliberately selected.

## Correctness

| Model | Both passed | Guided alone passed | Git alone passed | Both failed |
| --- | ---: | ---: | ---: | ---: |
| `gpt-6.3-astra` | 23 | 0 | 0 | 1 |
| `gpt-6.2-sol` | 23 | 1 | 0 | 0 |

Each cell below gives Git passes followed by guided passes, out of two models per setup. The [case descriptions](README.md) identify each task.

| Task family | 1 Current | 2 Split | 3 Stale | 4 Conflicting | 5 Unrelated | 6 Empty |
| --- | --- | --- | --- | --- | --- | --- |
| D Diagnose | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 | 1 / 1 | 2 / 2 |
| R Repair | 2 / 2 | 2 / 2 | 1 / 2 | 2 / 2 | 2 / 2 | 2 / 2 |
| X Extend | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 |
| V Review | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 | 2 / 2 |

- **R3, run 38.** All 48 patches built and passed the private checks. This Git submission alone failed its visible suite. Its added test required an approved decision to come first when two titles matched equally. Swapping the IDs changed the order in both the patch and the historical fix. The suite failed twice during review. If the unstable test were disregarded, the setups would tie at 47 passes each.
- **D5, runs 53 and 54.** Both answers correctly reported lines 2 and 3 for the local record and lines 1 and 3 for the peer. Neither explained that the peer record is validated in its own project while citations are scanned locally. The [rubric](rubric.tsv) required that distinction, although the request emphasized which lines should appear. Accepting just the line sets would add one pass to each setup.

## Retrieval and use

All 48 guided sessions searched. The first three results of the first successful search contained at least one target in **16 of 16** current or split sessions. They contained every target in 14. Agents eventually opened all the required records in 15. Run 30 solved the deleted-parent case after opening only the alias report. It missed the second inventory record.

Both conflicting recommendations appeared in the first three results in 4 of 8 conflict sessions. All eight eventually opened both. The answers distinguished prior proposals from the current behavior or requirement. No guided session failed where Git passed. The review found no case where reliance on an old or irrelevant claim produced a wrong answer.

Of the 48 guided answers, 23 connected a record to an implementation, check or conclusion. Another 17 explicitly set aside advice or an unrelated match. Eight had no records available. Some background notes helped agents check compatibility even though they did not address the main change. These judgments describe the answers. They cannot establish which steps the agent would have taken without a lookup.

**Empty stores are the clearest opportunity to save work.** The eight empty sessions made 142 history calls, including 74 successful searches with zero records and 20 calls returning errors. Both setups passed all eight. Across all histories there were 747 calls and 37 errors, including 19 failed attempts to open records. A useful next experiment would tell the agent when the entire local store is empty and measure whether it stops searching sooner. A single query with no matches cannot establish that the store is empty.

## Time and usage

The following are medians over all 24 attempts per setup for each model, plus total reported tokens. Input includes cached reads once. Shell calls can contain several CLI invocations. Timing includes prompt assembly and startup and excludes setup and grading. Up to four sessions ran concurrently.

| Model | Setup | Seconds | Shell calls | Tokens per attempt | Total tokens |
| --- | --- | ---: | ---: | ---: | ---: |
| `gpt-6.3-astra` | Git | 48.0 | 8.5 | 154,416.5 | 6,306,634 |
| `gpt-6.3-astra` | Guided | 55.6 | 9 | 168,713 | 6,839,080 |
| `gpt-6.2-sol` | Git | 63.9 | 11.5 | 318,045.5 | 10,454,615 |
| `gpt-6.2-sol` | Guided | 71.1 | 18.5 | 291,574 | 10,886,899 |

On the 23 pairs per model where both passed, guided sessions used about **7.5% more total tokens** for each model. Summed elapsed time increased by 4.8% for Astra and 11.2% for Sol. Times below are sums of individual session durations.

| Model | Git seconds | Guided seconds | Git tokens | Guided tokens |
| --- | ---: | ---: | ---: | ---: |
| `gpt-6.3-astra` | 1,649.3 | 1,728.6 | 6,252,537 | 6,719,300 |
| `gpt-6.2-sol` | 2,045.8 | 2,274.8 | 9,741,135 | 10,467,855 |

## Scope and review limits

The [runner at 8fa794f](README.md#run-locally) used Lorebin build `f835f26`, Zig 0.17.1 and Codex CLI 0.178.0 at medium effort on macOS. The protocol digest was `38434966c5be80670ad2259d278158bb801370a0e7aed2693bd788194e7d2a43`. All 24 original suites passed before collection. Each patch grader rejected the starting behavior and an incomplete variant, then accepted the historical fix. The two setups shared their filtered Git history and sample inputs. The guided setup added the current skill, CLI and synthetic records. This comparison cannot separate their effects or compare releases.

There were 97 attempts for 96 scored sessions. The original Git run 74 opened an installed skill stub outside the checkout. Its replacement used the same request and inputs in a fresh checkout. Both passed. The audit found directory listings of installed skills in other sessions, so isolation was imperfect. Every scored session completed within its limit and reported usage.

One reviewer scored randomized, masked outputs in batches before examining the retrieval logs. Some answers revealed their setup, and the replacement was identifiable. There was no independent second review. The logs capture commands and record IDs. They cannot establish that every passage was read or that every intermediate mistake was observed.
