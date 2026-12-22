# Lorebin benchmark

This benchmark compares Lorebin with common ways to search project notes. The offline part runs the real `lorebin` executable on fixed questions and scores it against an answer key. It uses no models, API keys or network access. The online part, which will test Lorebin with a model from OpenAI and one from Anthropic, is not built yet.

## Run the offline benchmark

You need Git, `tar`, Node.js 24 or later and a full clone of this repository. Run these commands from the repository root.

```sh
zig build -Doptimize=ReleaseSafe
node benchmark/offline/run.cjs
```

The command prints a report and the directory that holds `report.md` and `results.json`. The JSON file has the outcome of every case. Use `--out DIR` to choose the directory and `--lorebin PATH` to test another executable. To run part of the benchmark, list the areas, for example `--only find,cost`.

To compare two builds, pass the older one as the baseline.

```sh
node benchmark/offline/run.cjs --baseline PATH_TO_OLDER_LOREBIN
```

The command exits with 1 if the newer build fails a case that the older build passed, even if it improves elsewhere. The baseline must support the current commands, including `extends` links.

The [saved results](offline/RESULTS.md) cover the current source. Update them when a change affects a score.

## What it measures

| Area | Question | Compared with |
| --- | --- | --- |
| Find | Does one search return all the evidence for a question? | BM25, word overlap and Git log |
| Decide | Does Lorebin return the approved value or measurement, and refuse when it is unknown or disputed? | The answer key |
| Notice | Does Lorebin show the memory that a code change or a new version affects? | BM25 and file paths for code changes, the answer key for planned checks |
| Check | Does Lorebin catch mistakes in memories without complaining about valid ones? | The answer key |
| Cost | How long does a search take, and how much does it print? | Another build |

The areas have separate scores because an average would hide what each one shows.

### Find

| Set | Questions | Records searched |
| --- | --- | --- |
| Project | 36 questions about Lorebin's own development | Every record in this repository at a pinned commit |
| Unrelated | 24 questions the project has no records about | The same records |
| Engineering | 12 questions, each asked of four short histories | Eight invented notes per history, with similar names, retracted results and conflicting rules |

We sampled the project records with a fixed seed and wrote the questions before running any search on them. The [project cases](cases/project.json) give the record and the exact sentence that answers each question. Half of the project and unrelated questions are marked `held`. Do not use them to tune ranking or the cutoff for unrelated questions.

Nine of the 48 engineering histories lack an answer, so the scores leave them out. Earlier Lorebin versions were tuned on the [engineering cases](cases/engineering.json), so treat that score as a regression check.

| Method | How it searches |
| --- | --- |
| Lorebin | It runs `recall` once with the original question. |
| BM25 | It ranks records with SQLite full-text search and English stemming, then picks the best paragraphs from each. |
| Word overlap | It ranks records and paragraphs by the number of different words they share with the question. |
| Git log | It returns the newest commit messages that contain any significant word from the question. It runs only on the engineering set. |

Every method gets the same question and can return up to three records and 2,400 bytes of passages. Titles do not count toward the limit.

- **Complete evidence** means that the results contain every sentence needed to answer the question, each under the right record.
- **Right record** ignores which passage was returned. It shows whether a miss came from ranking the record or choosing the passage.
- **Typo** questions swap two letters in one long word.
- **Nothing returned** is the correct result for an unrelated question. BM25 and word overlap have no cutoff, so they return something whenever a word matches.

### Notice

The [18 code changes](cases/diffs.json) edit Lorebin's source at the pinned commit. Each one touches something that a record explains. Lorebin runs `review --diff`. BM25 searches for the words in the changed lines, and the file path method returns the newest records that list the file.

### Check

The benchmark makes one mistake at a time in a small project. It then notes whether Lorebin blocked it, warned on save, reported it in `doctor` as a problem or as advice, or missed it. Some mistakes go beyond what Lorebin promises to catch. For example, Lorebin suggests only names that are one edit away, and it lets an exception set a value to null.

### Cost

Cost measures the full `recall` process, including startup, with the project records alone and with generated notes added. Compare timings only within one run.

## Limits

The project set covers one project, and its records were written with Lorebin in mind. One author wrote the questions, the code changes and the answer key. A search that finds the same answer in a different record counts as a miss for every method. With 36 questions, a difference of a few cases can be chance.

Decide and the planned checks in Notice follow documented behavior, so a full score there means that Lorebin does what it says. The counts in Check depend on how many variations we generate. Read each row by itself.

The scores describe single commands. They do not show whether an agent would search again or use the evidence well.
