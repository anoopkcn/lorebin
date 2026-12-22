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

## Cost

| Records | Build | Index (ms) | Median recall (ms) | p95 recall (ms) | Mean printed bytes | Complete evidence |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 182 | Lorebin | 18 | 8.1 | 12.5 | 3176 | 25/36 |
| 1000 | Lorebin | 25 | 9.2 | 19.0 | 3029 | 25/36 |
| 10000 | Lorebin | 154 | 13.3 | 50.9 | 2979 | 24/36 |
