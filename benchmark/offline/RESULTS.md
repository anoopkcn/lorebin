# Offline benchmark results

See [Search changes for 0.21.0](#search-changes-for-0210) for the comparison with 0.20.2 and the release recommendations.

Find, Decide, Notice and Check use the packaged macOS arm64 build of Lorebin 0.19.0 from commit `56d3ffe`. The benchmark ran on an Apple M6 with Node.js v26.15.1 on 2026-12-25.

## Find

| Measure | Lorebin | BM25 | Word overlap | Git log |
| --- | ---: | ---: | ---: | ---: |
| Project questions, complete evidence | 25/36 | 20/36 | 14/36 | - |
| Project questions, open half | 16/18 | 13/18 | 7/18 | - |
| Project questions, held-out half | 9/18 | 7/18 | 7/18 | - |
| Project questions, right record in top three | 28/36 | 24/36 | 15/36 | - |
| Project questions, right record first | 16/36 | 16/36 | 10/36 | - |
| Project questions with a typo, complete evidence | 24/36 | 17/36 | 12/36 | - |
| Unrelated questions, nothing returned | 6/24 | 0/24 | 0/24 | - |
| Unrelated questions, held-out half | 2/12 | 0/12 | 0/12 | - |
| Engineering histories, complete evidence | 39/39 | 5/39 | 11/39 | 0/39 |
| Engineering histories with a typo, complete evidence | 39/39 | 5/39 | 9/39 | 3/39 |

## Decide

| Measure | Lorebin |
| --- | ---: |
| Settled value returned | 8/8 |
| Unknown reported | 13/13 |
| Conflict reported | 3/3 |

## Notice

| Measure | Lorebin | BM25 | File path |
| --- | ---: | ---: | ---: |
| Code change, affected record in top three | 14/18 | 11/18 | 10/18 |
| Code change, affected record first | 10/18 | 9/18 | 6/18 |
| Check due, reported | 6/6 | - | - |
| Check not due, stays quiet | 8/8 | - | - |

## Check

### Lorebin

| Case | Blocked | Warned on save | Doctor problem | Doctor advice | Missed | Total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Wrong link verb in a command | 240 | 0 | 0 | 0 | 0 | 240 |
| Wrong link verb in a hand-edited file | 0 | 0 | 240 | 0 | 0 | 240 |
| Property on an incompatible link | 43 | 0 | 0 | 0 | 0 | 43 |
| Exception with different fields or types | 8 | 0 | 0 | 0 | 1 | 9 |
| Main rule changed without its exception | 0 | 0 | 8 | 0 | 1 | 9 |
| Misspelled name, one edit | 0 | 47 | 0 | 0 | 1 | 48 |
| Misspelled name, two edits | 0 | 4 | 0 | 0 | 20 | 24 |
| Misspelled name, no search index yet | 0 | 11 | 0 | 0 | 0 | 11 |
| Misspelled field, one edit | 0 | 0 | 20 | 8 | 0 | 28 |
| Misspelled field, two edits | 0 | 0 | 5 | 9 | 0 | 14 |

The same checks on valid changes should stay quiet.

| Case | Blocked | Warned on save | Doctor problem | Doctor advice | Quiet | Total |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Correct link | 0 | 0 | 0 | 0 | 15 | 15 |
| Property on a compatible link | 0 | 0 | 0 | 1 | 4 | 5 |
| Correct exception | 0 | 0 | 0 | 0 | 6 | 6 |
| New or similar name | 0 | 1 | 0 | 0 | 17 | 18 |
| Custom field | 0 | 0 | 0 | 5 | 0 | 5 |

## Trace

The development build on top of `a78322f` adds `--follow`. Its default trace returned the same record IDs in the same order as the packaged 0.19.1 build in all 216 comparisons. Both builds ran on the machine and date above.

The benchmark supplies the question type and allows five steps. With the starting memory given, `--follow` raised exact answers from 6 to 15 out of 18 invented questions with complete links. With one needed link missing, both modes found every needed record for only 2 of 18 questions.

We also compared two builds of `--follow`. The first skipped general citations. The second checked direct `source` citations when a branch ran out of more specific links. On the 14 held-out project questions, the second build found four more needed records and two more unrelated ones. The table counts results from the given starting memory. Counts exclude the starting memory and optional records.

| Method | Complete answers | Exact answers | Needed records found | Unrelated records |
| --- | ---: | ---: | ---: | ---: |
| Default trace | 7/14 | 3/14 | 19/36 | 64 |
| `--follow` without general citations | 4/14 | 2/14 | 15/36 | 4 |
| `--follow` with direct citations | 6/14 | 4/14 | 19/36 | 6 |

When a general citation replaced a needed link, the second build found all the evidence on 7 of 15 invented questions, up from 2. When the link was missing and the added citation was wrong, it returned three more unrelated records. A citation alone does not establish a dependency.

The following tables use the second build. The benchmark scores the retrieved records. An agent still has to choose the direction and interpret the evidence.

### Questions with every needed record and no extras

| Measure | Lorebin | Lorebin with `--follow` | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Complete links | 6/18 | 15/18 | 5/18 | 0/18 | 6/18 |
| One needed link missing | 0/18 | 0/18 | 5/18 | 0/18 | 0/18 |
| One wrong link added | 6/18 | 15/18 | 5/18 | 0/18 | 0/18 |
| Needed link replaced by a citation | 0/15 | 5/15 | 3/15 | 0/15 | 7/15 |
| Missing link and a wrong citation | 0/15 | 0/15 | 3/15 | 0/15 | 0/15 |
| Project records, open half | 3/10 | 6/10 | 1/10 | 0/10 | 1/10 |
| Project records, held-out half | 3/14 | 4/14 | 1/14 | 0/14 | 3/14 |
| Question only, complete links | 6/18 | 13/18 | 5/18 | 0/18 | 4/18 |
| Question only, open half | 3/10 | 6/10 | 1/10 | 0/10 | 1/10 |
| Question only, held-out half | 3/14 | 4/14 | 2/14 | 0/14 | 3/14 |

### Questions with every needed record

| Measure | Lorebin | Lorebin with `--follow` | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Complete links | 14/18 | 18/18 | 5/18 | 10/18 | 13/18 |
| One needed link missing | 2/18 | 2/18 | 5/18 | 10/18 | 1/18 |
| One wrong link added | 14/18 | 18/18 | 5/18 | 10/18 | 13/18 |
| Needed link replaced by a citation | 2/15 | 7/15 | 3/15 | 7/15 | 11/15 |
| Missing link and a wrong citation | 2/15 | 2/15 | 3/15 | 7/15 | 0/15 |
| Project records, open half | 7/10 | 10/10 | 1/10 | 3/10 | 10/10 |
| Project records, held-out half | 7/14 | 6/14 | 1/14 | 6/14 | 11/14 |
| Question only, complete links | 14/18 | 16/18 | 5/18 | 8/18 | 12/18 |
| Question only, open half | 5/10 | 7/10 | 1/10 | 2/10 | 5/10 |
| Question only, held-out half | 7/14 | 6/14 | 2/14 | 5/14 | 10/14 |

### Needed records found out of all needed records

| Set | Lorebin | Lorebin with `--follow` | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Complete links | 34/40 | 40/40 | 18/40 | 29/40 | 28/40 |
| One needed link missing | 13/40 | 15/40 | 18/40 | 29/40 | 12/40 |
| One wrong link added | 34/40 | 40/40 | 18/40 | 29/40 | 31/40 |
| Needed link replaced by a citation | 13/37 | 26/37 | 16/37 | 26/37 | 27/37 |
| Missing link and a wrong citation | 13/37 | 15/37 | 16/37 | 26/37 | 14/37 |
| Project records, open half | 15/22 | 22/22 | 5/22 | 10/22 | 22/22 |
| Project records, held-out half | 19/36 | 19/36 | 12/36 | 20/36 | 26/36 |
| Question only, complete links | 34/40 | 38/40 | 18/40 | 24/40 | 27/40 |
| Question only, open half | 8/22 | 13/22 | 3/22 | 7/22 | 13/22 |
| Question only, held-out half | 19/36 | 19/36 | 11/36 | 16/36 | 19/36 |

### Needed records found out of all returned records

| Set | Lorebin | Lorebin with `--follow` | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Complete links | 34/59 | 40/47 | 18/40 | 29/173 | 28/44 |
| One needed link missing | 13/35 | 15/23 | 18/40 | 29/173 | 12/23 |
| One wrong link added | 34/59 | 40/47 | 18/40 | 29/173 | 31/66 |
| Needed link replaced by a citation | 13/34 | 26/33 | 16/37 | 26/143 | 27/35 |
| Missing link and a wrong citation | 13/34 | 15/25 | 16/37 | 26/143 | 14/38 |
| Project records, open half | 15/59 | 22/37 | 5/20 | 10/95 | 22/104 |
| Project records, held-out half | 19/83 | 19/25 | 12/28 | 20/129 | 26/78 |
| Question only, complete links | 34/59 | 38/46 | 18/40 | 24/173 | 27/47 |
| Question only, open half | 8/29 | 13/22 | 3/20 | 7/96 | 13/70 |
| Question only, held-out half | 19/87 | 19/25 | 11/28 | 16/129 | 19/44 |

### Text leads on the open questions

With one link removed from each chain, the focused trace missed evidence on all eight open questions. Adding text leads recovered every required ID across these questions and introduced five unrelated records. When the links were intact, text leads added five unrelated records and no new evidence.

We chose the filter using these open questions. It requires two words shared with a memory in the trace and a question word in the title or two in a matching passage. A task suggested as a reason or a note suggested as an effect needs three question words in the title.

We measured this change separately from changes to the saved links that a trace follows. Each method starts at the given memory and keeps the full focused trace. BM25 and `--leads` can each add up to three distinct records per question. A complete answer includes every required ID. Each row covers eight questions.

| Variant | Trace complete | With BM25 | With leads | Trace unrelated | With BM25 | With leads |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Intact links | 8 | 8 | 8 | 0 | 24 | 5 |
| Missing link | 0 | 5 | 8 | 0 | 13 | 5 |
| Added citation | 8 | 8 | 8 | 0 | 24 | 5 |
| Missing link and added citation | 0 | 7 | 8 | 7 | 18 | 9 |
| Project snapshot | 6 | 7 | 8 | 12 | 35 | 29 |

On the project snapshot, text leads supplied the missing IDs for two questions at the cost of 17 additional unrelated records. One lead points to the current text of a record cited at an older revision. The scorer counts that ID, but the current text cannot substitute for the unverified pinned revision. Similar wording alone establishes no approval, dependency or replacement.

Run `node benchmark/offline/evidence.cjs --leads` to compare the methods with both starting conditions. When search supplied the starting memory in the missing-link cases, the trace alone produced no complete answers. Adding BM25 hits gave four complete answers with 13 unrelated records. Adding text leads gave eight complete answers with five unrelated records.

### Fresh evidence questions

The [new open set](../README.md#fresh-evidence-questions-for-0210) uses Lorebin 0.20.2 from `6049d422`, built with Zig 0.17.1 in `ReleaseSafe` mode. With the starting record given, the trace found all the required records for eight of eight invented questions with intact links. Removing one needed link from each case left no complete answers. Each row counts answers and unrelated records across eight questions.

| Variant | Start | Complete | Exact | Unrelated records |
| --- | --- | ---: | ---: | ---: |
| Intact links | Given | 8 | 8 | 0 |
| Intact links | Search | 7 | 7 | 0 |
| Missing link | Given | 0 | 0 | 0 |
| Missing link | Search | 0 | 0 | 0 |
| Added citation | Given | 8 | 8 | 0 |
| Added citation | Search | 7 | 7 | 0 |
| Missing link and added citation | Given | 0 | 0 | 7 |
| Missing link and added citation | Search | 0 | 0 | 6 |
| Project snapshot | Given | 6 | 6 | 12 |
| Project snapshot | Search | 6 | 6 | 12 |

Both project misses concern the rule for silent record mistakes. Its citation points to an earlier revision of the evidence. The later assessment of the rule appears under reasons, while the follow-up question asks for effects. All 12 unrelated records came from the question about the original decision.

Search found the intended rule and returned its checks and rationale for both questions. The same records were missing when the trace started directly at the rule, so changing the search passage would leave both gaps.

The development build on top of `756a7eb` shows assessments as context when an effects trace reaches a rule with no further dependents. It found the follow-up measurement in both starting modes. Each mode now has seven complete and exact answers out of eight, with the same 12 unrelated records. No open case lost evidence. The original decision still lacks the evidence pinned to an earlier revision.

## Typed links

With every link removed, `recall --expand` found all the needed records for 30 of 44 held-out questions. Ordinary recall with six matches did so for 21. Expansion gained ten complete answers and lost one. It returned 145 unrelated records across those questions, down from 176 with six matches. With the original links, ordinary recall found complete evidence for 34 questions.

The development build on top of `a78322f` ran on the machine and date above. Its default recall returned the same IDs in the same order as the packaged 0.19.1 build on all 110 questions with links. The projects and questions are invented. The scores measure retrieval, and an agent still needs to check each lead.

### Questions with every needed record

| Measure | Lorebin | No links, three | No links, six | No links, `--expand` | BM25, six records |
| --- | ---: | ---: | ---: | ---: | ---: |
| Open projects | 52/66 | 26/66 | 38/66 | 44/66 | 39/66 |
| Held-out projects | 34/44 | 18/44 | 21/44 | 30/44 | 22/44 |
| Held-out, why | 7/12 | 1/12 | 2/12 | 6/12 | 2/12 |
| Held-out, what is affected | 11/12 | 2/12 | 3/12 | 9/12 | 4/12 |
| Held-out, what came of it | 4/8 | 4/8 | 4/8 | 4/8 | 4/8 |
| Held-out, one record | 12/12 | 11/12 | 12/12 | 11/12 | 12/12 |

### Records returned across questions

| Method | Split | Needed records found | Unrelated records |
| --- | ---: | ---: | ---: |
| Lorebin | open | 107/128 | 211 |
| Lorebin | held | 73/84 | 133 |
| No links, three | open | 66/128 | 100 |
| No links, three | held | 46/84 | 66 |
| No links, six | open | 90/128 | 258 |
| No links, six | held | 57/84 | 176 |
| No links, `--expand` | open | 97/128 | 221 |
| No links, `--expand` | held | 69/84 | 145 |
| BM25, six records | open | 92/128 | 258 |
| BM25, six records | held | 57/84 | 177 |

## Weak matches

The new check warned on one of the four unanswered questions about the held-out projects, up from zero. It also caught 34 more questions from other projects and two more unrelated questions on the held-out sets. The cost was two more false warnings among 49 held-out answers with a needed record. The baseline comparison flags both as regressions.

All four questions about the held-out projects had unmatched words. So did 33 of the 49 useful held-out answers. We report the words so readers can see which part of the question to check. The word list alone does not count as a warning.

Previous Lorebin is `d1ffc10`. The development build adds the name and phrase checks. An initial run that skipped expansion on every warning lost one complete answer in each split. Keeping expansion available when enough words match restored both answers. The final comparison returned identical record IDs in the same order for all 110 Typed links questions, both with links and with `--expand` after removing the links. Both builds ran on the machine and date above.

Questions the project cannot answer, marked weak or returned empty:

| Measure | Lorebin | Previous Lorebin |
| --- | ---: | ---: |
| From another project, open | 156/198 | 132/198 |
| From another project, held-out | 295/352 | 261/352 |
| Unrelated to Lorebin, open | 12/12 | 12/12 |
| Unrelated to Lorebin, held-out | 9/12 | 7/12 |
| On the invented project's own topic, open | 6/6 | 6/6 |
| On the invented project's own topic, held-out | 1/4 | 0/4 |
| About Lorebin, open | 7/10 | 3/10 |

Answers that include a needed record, not marked weak:

| Measure | Lorebin | Previous Lorebin |
| --- | ---: | ---: |
| Open | 66/71 | 66/71 |
| Held-out | 45/49 | 47/49 |

### Missing options and named destinations

The development build on top of `6049d42` warned on all six unsupported [development questions](../cases/warnings.json). The 0.20.2 baseline warned on none. Both found the designated record for all six supported questions without warning. The pairs ask about the same topic with a different option or destination, such as JSON output and HTML output. We used these questions to design the check.

On the existing unanswered Lorebin questions, warnings or empty results rose from 7 of 10 to 9 of 10. The invented projects stayed at 6 of 6 on the open set and 1 of 4 on the held-out set. False warnings on useful answers stayed at 5 of 71 open and 4 of 49 held-out. All 110 linked and 110 expanded searches returned the same record IDs in the same order.

The paired comparison also checks the ten existing unanswered Lorebin questions. Across all 22 questions, with and without `--expand`, all 44 text and JSON comparisons matched after excluding the warning itself. This includes the linked records and text leads.

To repeat the comparison, set `BASELINE` to the absolute path of a 0.20.2 binary built from `6049d42`. Both builds used Zig 0.17.1 with `ReleaseSafe` on macOS arm64.

```sh
zig build -Doptimize=ReleaseSafe
node benchmark/offline/warnings.cjs --baseline "$BASELINE"
node benchmark/offline/run.cjs --only weak,typed --baseline "$BASELINE"
```

The [combined comparison](#why-the-warning-stays-out) uses `--held` on `warnings.cjs` to score the six reserved pairs separately.

## Cost

Previous Lorebin is commit `b107932`. Lorebin is the development build that reuses rankings and reads the next batch of records while indexing the current batch. Both used Zig 0.17.1 in `ReleaseSafe` mode on the machine and date above. The full offline comparison found no changes in grades.

The table gives the median of six runs of `--only cost`. Each build ran first three times. Each run rebuilt the index and asked 36 project questions three times each.

| Records | Build | Index (ms) | Median recall (ms) | p95 recall (ms) | Mean printed bytes | Complete evidence |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 182 | Lorebin | 17 | 7.5 | 9.0 | 3810 | 25/36 |
| 182 | Previous Lorebin | 17 | 7.4 | 8.9 | 3810 | 25/36 |
| 1000 | Lorebin | 27 | 8.2 | 11.0 | 3688 | 25/36 |
| 1000 | Previous Lorebin | 27 | 8.2 | 11.2 | 3688 | 25/36 |
| 10000 | Lorebin | 112 | 9.3 | 40.3 | 3579 | 24/36 |
| 10000 | Previous Lorebin | 171 | 11.4 | 42.1 | 3579 | 24/36 |

### First and repeated searches

Repeating a long question with `--expand` took 2.43 ms, down from 301.33 ms. Without a saved ranking, the same search took 276.16 ms, down from 301.51 ms. Listing and filtering by a rare type or tag also got faster without a saved ranking.

The [latency benchmark](latency.cjs) used 50,000 generated facts and 12 notes. Each time is the median of nine CLI calls including startup and JSON output. The runner alternated the builds and checked that every reply matched byte for byte. The first series used `--read-only` to prevent saving rankings. The repeat series followed one untimed call with writes enabled. The operating system could keep files in memory in both series.

| Command | No ranking before (ms) | No ranking after (ms) | Repeat before (ms) | Repeat after (ms) | Repeat speedup |
| --- | ---: | ---: | ---: | ---: | ---: |
| List notes | 9.02 | 1.80 | 8.92 | 1.68 | 5.32x |
| List by tag | 13.53 | 1.69 | 13.37 | 1.74 | 7.66x |
| Search notes | 75.97 | 6.86 | 75.85 | 6.69 | 11.34x |
| Short question | 30.65 | 30.76 | 30.57 | 2.07 | 14.77x |
| Long question | 178.82 | 152.30 | 178.93 | 2.35 | 76.25x |
| Long question with `--expand` | 301.51 | 276.16 | 301.33 | 2.43 | 124.22x |

The large gains on repeat searches depend on matching thousands of records in an unchanged project. This generated project has no Git evidence to verify. Lorebin still checks evidence on every call when records have it.

## Search changes for 0.21.0

Show rule assessments when an effects trace ends at a rule and offer text leads only on request. Keep the 0.20.2 warnings. The proposed warning caught four more unsupported requests on six held-out pairs, but it also flagged an answer that gave the right commands.

We froze the combined build at `65a3728`, including the scoring rules, before opening the reserved questions. It contains the assessment change from `b476b55`, text leads from `9a349cf` and warnings from `05aa0f2`. We compared it with 0.20.2 at `6049d422`. The selected build at `2ffb05d` drops the new warning logic and retains the benchmark. All three builds report version 0.20.2 because the comparisons preceded the version change.

### Where the trace helps

The assessment added one exact answer on the open project questions. It made no difference on the held-out project questions. All three builds chose the same starting IDs from search. The selected build reproduced every trace and lead from the combined build.

The [evidence questions](../README.md#fresh-evidence-questions-for-0210) use project history at `6049d422` and invented histories with controlled link changes. Each row covers eight questions. Each cell gives **complete answers, exact answers, unrelated records**. A complete answer includes all required IDs. An exact answer also has no unrelated IDs. The last two columns add at most three records per question to the combined trace. Search starts at the first local recall result. The runner supplies the direction in both modes.

| Set | Start | 0.20.2 trace | Combined trace | Plus BM25 | Plus `--leads` |
| --- | --- | ---: | ---: | ---: | ---: |
| Project, open | Given | 6, 6, 12 | 7, 7, 12 | 7, 0, 36 | 8, 1, 29 |
| Project, open | Search | 6, 6, 12 | 7, 7, 12 | 7, 0, 35 | 8, 1, 28 |
| Project, held out | Given | 4, 2, 2 | 4, 2, 2 | 8, 0, 20 | 5, 0, 17 |
| Project, held out | Search | 5, 3, 8 | 5, 3, 8 | 7, 0, 24 | 6, 0, 21 |
| Intact, open | Given | 8, 8, 0 | 8, 8, 0 | 8, 0, 24 | 8, 3, 5 |
| Intact, open | Search | 7, 7, 0 | 7, 7, 0 | 7, 0, 22 | 8, 3, 5 |
| Intact, held out | Given | 8, 8, 0 | 8, 8, 0 | 8, 0, 24 | 8, 3, 6 |
| Intact, held out | Search | 7, 7, 0 | 7, 7, 0 | 8, 0, 22 | 8, 3, 6 |
| Missing link, open | Given | 0, 0, 0 | 0, 0, 0 | 5, 0, 13 | 8, 3, 5 |
| Missing link, open | Search | 0, 0, 0 | 0, 0, 0 | 4, 0, 13 | 8, 3, 5 |
| Missing link, held out | Given | 0, 0, 0 | 0, 0, 0 | 5, 0, 13 | 6, 2, 5 |
| Missing link, held out | Search | 0, 0, 0 | 0, 0, 0 | 5, 0, 12 | 6, 2, 5 |
| Missing link and added citation, open | Given | 0, 0, 7 | 0, 0, 7 | 7, 0, 18 | 8, 0, 9 |
| Missing link and added citation, open | Search | 0, 0, 6 | 0, 0, 6 | 6, 0, 17 | 8, 0, 9 |
| Missing link and added citation, held out | Given | 0, 0, 7 | 0, 0, 7 | 5, 0, 20 | 7, 0, 9 |
| Missing link and added citation, held out | Search | 0, 0, 6 | 0, 0, 6 | 5, 0, 18 | 7, 1, 8 |

Adding a misleading citation to an intact chain gave the same scores as the intact rows. With one link missing and a known start, leads completed six held-out answers with five unrelated records. Raw BM25 completed five with 13 unrelated records.

On held-out project history, BM25 completed all eight from a known start. Leads completed only five and missed evidence about the protocol, command examples and verification. On the open project set, one lead found the current record by ID even though the saved citation refers to an earlier revision. Check the revision before relying on it.

No lead displaced a saved record. With a known start, extra suggestions cost five exact answers on the intact held-out chains. They also cost both exact answers on the held-out project questions about the origins of the protocol and verification changes. Use `--leads` when the saved links appear incomplete.

### Why the warning stays out

A missed warning means that an unsupported question returned matches without a warning. A false warning means the results included a needed record and still warned. All three builds found every designated source on the new pairs. The table counts errors, so smaller numbers are better.

| Check | 0.20.2 | Combined | Selected |
| --- | ---: | ---: | ---: |
| Missed, new open pairs | 6/6 | 0/6 | 6/6 |
| Missed, new held-out pairs | 5/6 | 1/6 | 5/6 |
| False, new open pairs | 0/6 | 0/6 | 0/6 |
| False, new held-out pairs | 0/6 | 1/6 | 0/6 |
| Missed, earlier Lorebin questions | 3/10 | 1/10 | 3/10 |
| Missed, invented project's own topic, open | 0/6 | 0/6 | 0/6 |
| Missed, invented project's own topic, held out | 3/4 | 3/4 | 3/4 |
| False, earlier useful answers, open | 5/71 | 5/71 | 5/71 |
| False, earlier useful answers, held out | 4/49 | 4/49 | 4/49 |

On the earlier questions from other projects, all builds missed 42/198 open and 57/352 held out. They missed 0/12 open and 3/12 held-out questions unrelated to Lorebin.

The question about updating the installed skill using the rebuilt CLI returned `f6gdg66tzqje` first. It says to run `zig build` and then `zig-out/bin/lorebin skill --setup`. The proposed detector treated "rebuilt CLI" as a name and warned because the answer describes the steps in other words. It also missed the unsupported request for approval through email. Across 44 open and 24 held-out comparisons, the IDs, text and JSON agreed after removing the warning itself. Reserve fresh questions before tuning again.

### Ordinary recall and cost

The standard recall comparison uses a project snapshot at `3394ea69`. Recall found complete evidence on 16/18 open and 9/18 held-out project questions, and on 39/39 invented engineering histories.

Both 0.20.2 and the combined build returned the same IDs in order across 183 searches, 216 default traces, 216 focused traces, 110 searches with typed links and 110 expanded searches. Of 2,320 paired results, only the two additional warnings on earlier Lorebin questions changed a score. The selected build matched 0.20.2 on all 2,320 scores and every recorded list of IDs.

We measured ordinary recall six times for each comparison, alternating which build ran first. Each run asked 36 questions three times per size. The first run at 10,000 records took 13.2 ms at the median for the combined build against 11.7 ms for 0.20.2. The difference did not persist. The selected build's median was 0.07 to 0.14 ms higher across the three sizes. The table reports the median of each measure across runs. Mean printed bytes were the same for all builds.

| Build compared with 0.20.2 | Records | 0.20.2 median (ms) | Build median (ms) | 0.20.2 p95 (ms) | Build p95 (ms) | Mean bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Combined | 182 | 9.50 | 9.53 | 11.31 | 11.22 | 3,810 |
| Combined | 1,000 | 10.13 | 10.15 | 13.17 | 13.17 | 3,688 |
| Combined | 10,000 | 12.31 | 11.57 | 43.80 | 43.44 | 3,579 |
| Selected | 182 | 9.75 | 9.82 | 11.56 | 11.60 | 3,810 |
| Selected | 1,000 | 10.28 | 10.42 | 13.40 | 13.63 | 3,688 |
| Selected | 10,000 | 11.60 | 11.69 | 43.20 | 43.51 | 3,579 |

On eight open project questions with given starts, the median focused trace took 1.96 ms on 0.20.2 and 1.88 ms on the selected build. Adding leads took 4.68 ms and increased mean text output from 875 to 2,303 bytes. We rotated the three methods over nine rounds after warming the index. Each method ran 72 times with `--depth 5 --limit 200`, including CLI startup. These local timings depend on the machine and its load.

### Reproduce the comparison

Build each revision in a separate checkout with Zig 0.17.1 and `zig build -Doptimize=ReleaseSafe`. Set `BASELINE` to the absolute path of the binary from `6049d422`. Run these commands from each candidate checkout. We used Node.js 26.15.1 on an Apple M6 running macOS.

```sh
node --test benchmark/offline/*.test.cjs
node benchmark/offline/run.cjs --baseline "$BASELINE" --out zig-out/comparison
compare_evidence() {
    split=$1
    shift
    node benchmark/offline/evidence.cjs "$@" --lorebin "$BASELINE" --out "zig-out/$split-baseline.json"
    node benchmark/offline/evidence.cjs "$@" --leads --out "zig-out/$split-candidate.json"
    node benchmark/offline/warnings.cjs "$@" --baseline "$BASELINE"
}
compare_evidence open
compare_evidence held --held
```

For the five extra timing runs, use `node benchmark/offline/run.cjs --only cost` with both binary paths. Alternate which build you pass as `--lorebin` and which you pass as `--baseline`.
