# Offline benchmark results

The check, trace, typed links and weak matches results use Lorebin 0.17.3 from the working tree on 2026-12-24. The other results use Lorebin 0.17.0 from 2026-12-22. Both runs used Apple M6 (darwin-arm64) with Node.js v26.15.1.

## Find

| Measure | Lorebin | BM25 | Word overlap | Git log |
| --- | ---: | ---: | ---: | ---: |
| Project questions, complete evidence | 25/36 | 20/36 | 14/36 | - |
| Project questions, open half | 16/18 | 13/18 | 7/18 | - |
| Project questions, held-out half | 9/18 | 7/18 | 7/18 | - |
| Project questions, right record in top three | 28/36 | 24/36 | 15/36 | - |
| Project questions, right record first | 16/36 | 16/36 | 10/36 | - |
| Project questions with a typo, complete evidence | 23/36 | 17/36 | 12/36 | - |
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

Questions answered with every needed record and no others:

| Measure | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 6/18 | 5/18 | 0/18 | 6/18 |
| One needed link missing | 0/18 | 5/18 | 0/18 | 0/18 |
| One wrong link added | 6/18 | 5/18 | 0/18 | 0/18 |
| Project records, open half | 3/10 | 1/10 | 0/10 | 1/10 |
| Project records, held-out half | 3/14 | 1/14 | 0/14 | 3/14 |
| Question only, complete links | 6/18 | 5/18 | 0/18 | 4/18 |
| Question only, open half | 3/10 | 1/10 | 0/10 | 1/10 |
| Question only, held-out half | 3/14 | 2/14 | 0/14 | 3/14 |

Questions answered with every needed record:

| Measure | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 14/18 | 5/18 | 10/18 | 13/18 |
| One needed link missing | 2/18 | 5/18 | 10/18 | 1/18 |
| One wrong link added | 14/18 | 5/18 | 10/18 | 13/18 |
| Project records, open half | 7/10 | 1/10 | 3/10 | 10/10 |
| Project records, held-out half | 7/14 | 1/14 | 5/14 | 11/14 |
| Question only, complete links | 14/18 | 5/18 | 8/18 | 12/18 |
| Question only, open half | 5/10 | 1/10 | 2/10 | 5/10 |
| Question only, held-out half | 7/14 | 2/14 | 5/14 | 10/14 |

Needed records found, out of all needed records:

| Set | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 34/40 | 18/40 | 29/40 | 28/40 |
| One needed link missing | 13/40 | 18/40 | 29/40 | 12/40 |
| One wrong link added | 34/40 | 18/40 | 29/40 | 31/40 |
| Project records, open half | 15/22 | 4/22 | 10/22 | 22/22 |
| Project records, held-out half | 19/36 | 12/36 | 19/36 | 26/36 |
| Question only, complete links | 34/40 | 18/40 | 24/40 | 27/40 |
| Question only, open half | 8/22 | 3/22 | 7/22 | 13/22 |
| Question only, held-out half | 19/36 | 11/36 | 16/36 | 19/36 |

Returned records that belong in the answer, out of all returned records:

| Set | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 34/59 | 18/40 | 29/173 | 28/44 |
| One needed link missing | 13/35 | 18/40 | 29/173 | 12/23 |
| One wrong link added | 34/59 | 18/40 | 29/173 | 31/66 |
| Project records, open half | 15/59 | 4/19 | 10/95 | 22/104 |
| Project records, held-out half | 19/83 | 12/28 | 19/129 | 26/78 |
| Question only, complete links | 34/59 | 18/40 | 24/173 | 27/47 |
| Question only, open half | 8/29 | 3/20 | 7/95 | 13/70 |
| Question only, held-out half | 19/87 | 11/28 | 16/129 | 19/44 |

## Typed links

Questions answered with every needed record:

| Measure | Lorebin | Lorebin without links, six records | BM25, six records |
| --- | ---: | ---: | ---: |
| Open projects | 51/66 | 37/66 | 39/66 |
| Held-out projects | 34/44 | 21/44 | 22/44 |
| Held-out, why | 7/12 | 2/12 | 2/12 |
| Held-out, what is affected | 11/12 | 3/12 | 4/12 |
| Held-out, what came of it | 4/8 | 4/8 | 4/8 |
| Held-out, one record | 12/12 | 12/12 | 12/12 |

## Weak matches

Questions the project cannot answer, marked weak or returned empty:

| Measure | Lorebin |
| --- | ---: |
| From another project, open | 130/198 |
| From another project, held-out | 260/352 |
| Unrelated to software | 15/24 |
| On the project's own topic | 2/10 |

Answers that include a needed record, not marked weak:

| Measure | Lorebin |
| --- | ---: |
| Open | 65/70 |
| Held-out | 47/49 |

## Cost

| Records | Build | Index (ms) | Median recall (ms) | p95 recall (ms) | Mean printed bytes | Complete evidence |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 182 | Lorebin | 18 | 8.3 | 13.1 | 3765 | 25/36 |
| 1000 | Lorebin | 25 | 9.5 | 14.5 | 3661 | 25/36 |
| 10000 | Lorebin | 154 | 13.7 | 49.4 | 3542 | 24/36 |
