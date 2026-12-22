# Offline benchmark results

Lorebin is lorebin 0.17.0. Run on Apple M6 (darwin-arm64) with Node.js v26.15.1, 2026-12-22.

## Find

| Measure | Lorebin | BM25 | Word overlap | Git log |
| --- | ---: | ---: | ---: | ---: |
| Project questions, complete evidence | 25/36 | 20/36 | 14/36 | - |
| Project questions, open half | 16/18 | 13/18 | 7/18 | - |
| Project questions, held-out half | 9/18 | 7/18 | 7/18 | - |
| Project questions, right record in top three | 28/36 | 24/36 | 15/36 | - |
| Project questions, right record first | 16/36 | 16/36 | 10/36 | - |
| Project questions with a typo, complete evidence | 23/36 | 17/36 | 12/36 | - |
| Unrelated questions, nothing returned | 17/24 | 0/24 | 0/24 | - |
| Unrelated questions, held-out half | 5/12 | 0/12 | 0/12 | - |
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
| Two memories linked as contradicting | 0 | 0 | 0 | 16 | 0 | 16 |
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
| Correct exception | 0 | 0 | 0 | 0 | 6 | 6 |
| New or similar name | 0 | 1 | 0 | 0 | 17 | 18 |
| Custom field | 0 | 0 | 0 | 5 | 0 | 5 |

## Trace

Questions answered with every needed record and no others:

| Measure | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 15/18 | 5/18 | 0/18 | 6/18 |
| One needed link missing | 0/18 | 5/18 | 0/18 | 0/18 |
| One wrong link added | 3/18 | 5/18 | 0/18 | 0/18 |
| Project records | 5/10 | 1/10 | 0/10 | 1/10 |
| Question only, complete links | 12/18 | 5/18 | 0/18 | 4/18 |
| Question only, project records | 5/10 | 1/10 | 0/10 | 1/10 |

Questions answered with every needed record:

| Measure | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 18/18 | 5/18 | 10/18 | 13/18 |
| One needed link missing | 2/18 | 5/18 | 10/18 | 1/18 |
| One wrong link added | 18/18 | 5/18 | 10/18 | 13/18 |
| Project records | 10/10 | 1/10 | 3/10 | 10/10 |
| Question only, complete links | 14/18 | 5/18 | 8/18 | 12/18 |
| Question only, project records | 7/10 | 1/10 | 2/10 | 5/10 |

Needed records found, out of all needed records:

| Set | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 40/40 | 18/40 | 29/40 | 28/40 |
| One needed link missing | 15/40 | 18/40 | 29/40 | 12/40 |
| One wrong link added | 40/40 | 18/40 | 29/40 | 31/40 |
| Project records | 22/22 | 4/22 | 10/22 | 22/22 |
| Question only, complete links | 36/40 | 18/40 | 24/40 | 27/40 |
| Question only, project records | 14/22 | 3/22 | 7/22 | 13/22 |

Returned records that belong in the answer, out of all returned records:

| Set | Lorebin | BM25 | BM25, ten records | Links without verbs |
| --- | ---: | ---: | ---: | ---: |
| Complete links | 40/47 | 18/40 | 29/175 | 28/44 |
| One needed link missing | 15/23 | 18/40 | 29/175 | 12/23 |
| One wrong link added | 40/62 | 18/40 | 29/175 | 31/66 |
| Project records | 22/73 | 4/19 | 10/95 | 22/104 |
| Question only, complete links | 36/40 | 18/40 | 24/175 | 27/47 |
| Question only, project records | 14/42 | 3/20 | 7/95 | 13/70 |

## Cost

| Records | Build | Index (ms) | Median recall (ms) | p95 recall (ms) | Mean printed bytes | Complete evidence |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 182 | Lorebin | 18 | 7.8 | 12.6 | 3176 | 25/36 |
| 1000 | Lorebin | 25 | 8.8 | 13.5 | 3029 | 25/36 |
| 10000 | Lorebin | 153 | 13.4 | 48.6 | 2979 | 24/36 |
