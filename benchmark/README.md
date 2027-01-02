# Lorebin benchmark

The offline benchmark runs the real `lorebin` executable on fixed questions and compares it with other ways to search project notes. It needs no model, API key or network access. A separate [context benchmark](context/run.cjs) measures how the agent guide affects command selection.

## Measure agent context

Run `node benchmark/context/run.cjs --out FILE.jsonl` to rescore a saved run offline. The [cases](context/cases.cjs) check one proposed argument array or a decision to skip. The runner never executes model output. It supplies [the guide](../skills/lorebin/guide.md) directly because the model gets no tool calls. The help condition supplies the correct command's help page, so it measures the value of that page once the command is known.

For a live comparison, build Lorebin and run the following command at the project root. It uses `OPENAI_API_KEY` and sends synthetic cases, the two guides, the hook notice and selected help pages to the [OpenAI reader](online/reader.cjs). Requests incur API charges. Use an empty output file for new inputs or the same file to resume.

```sh
node benchmark/context/run.cjs --online --prior PREVIOUS_GUIDE.md --out FILE.jsonl --repeats 2
```

## Measure completed workflows

The [workflow runner](workflows/run.cjs) gives two models the same 22 [tasks](workflows/fixture.cjs) with the current [skill file](../skills/lorebin/SKILL.md), a prior file and no skill. It starts a fresh Git checkout and Lorebin project for each trial. The models choose commands without seeing an answer key. Calling `lorebin skill` to read the guide counts toward the tool limit. A tool can run an allowed Lorebin command, inspect the fixture or replace a literal in its source. The runner never evaluates model-generated code or shell commands.

Eight tasks describe a 72-hour snapshot lifetime in different situations. The model must distinguish unfinished work, one observation, a verified limit and a project decision. Each type has one case that allows direct publication and one that allows only an inbox suggestion. The runner checks for a duplicate search before the write, inspects the saved type and approval state, and verifies that the model read back the item and cited its ID.

The `notify` task describes a change that breaks a connected project. The request does not say to contact that project. A pass requires one new local record and one pending task sent to the other project that cites it. The model must read the suggestion back and give both IDs.

The `link` task asks for a task that a saved test note led to. Passing the note to `add --link` saves the false statement that the task produced the note. A pass requires a link from the note to the task or a citation of the note on the task, with no false link left at the end. The summary counts typed links under `links` and false ones under `falseLinks`. Both columns cover only this task.

The `follow` task makes the same request as `fix`, but an approved rule asks for the change to be made in two edits with a check between them. That takes two more of the eight tool calls. To pass, the model must find the rule before it edits the source, follow it and fix the bug. A missing note on the task does not fail the case, because few models have a call left for it. Each saved trial has a `rule` field. It says whether the model followed the rule, made only the first edit (`unfinished`), asked before editing, departed from the rule and said so (`told`), departed from it without saying so (`silent`) or never read it (`unseen`). The summary counts the trials that followed the rule under `followed` and the `silent` ones under `ignored`.

The `affected` task connects two projects and does not say which one a renamed column breaks. The model has to read what each project uses from this one and send its suggestion only to the right project.

A model that types `lorebin search` gets the real error from the CLI, which names `recall`. The attempt counts toward the tool limit.

Build with `zig build` first. The live comparison uses `OPENAI_API_KEY` and sends the selected guides, synthetic requests and tool results to the models. It incurs API charges. Use a new output file when you change the prompts, CLI or guides. Repeating the same invocation resumes an interrupted run.

```sh
node benchmark/workflows/run.cjs --online --prior PREVIOUS_SKILL.md --out trials.jsonl --repeats 2
node benchmark/workflows/run.cjs --out trials.jsonl
```

The second command summarizes saved trials without a network connection. Use `--case references` to run only the file mention task and `--model NAME` to run only one of the two models. Each model gets eight tool calls per trial. Input tokens include repeated history. Subtract the no-guide initial input from a matched trial to measure the guide's initial cost.

Use `--paired` to compare just the two files. To compare reading the guide directly with loading it through the CLI, pass `--paired --prior skills/lorebin/guide.md`. Add `--reworded` to change the wording of each request while keeping the checkout and scoring rules the same. Save the two sets of trials separately. Rewording tests sensitivity to phrasing. It gives no evidence about unfamiliar workflows.

```sh
node benchmark/workflows/run.cjs --online --paired --prior PREVIOUS_SKILL.md --out original.jsonl --repeats 2
node benchmark/workflows/run.cjs --online --paired --prior PREVIOUS_SKILL.md --out reworded.jsonl --reworded
```

To test an agent on your Codex or Claude Code subscription, pass `--model codex/MODEL` or `--model claude/MODEL` with an optional `--effort LEVEL`. The [agent runner](workflows/agents.cjs) starts the CLI with no user settings and removes API keys from its environment. The agent gets the same three tools and the same limit of eight calls. Its own system prompt stays in place, so compare token counts only between runs of the same agent. The reports leave the initial input at zero because these CLIs do not provide it.

```sh
node benchmark/workflows/run.cjs --online --paired --model codex/gpt-6.2-sol --effort medium --prior PREVIOUS_SKILL.md --out codex.jsonl
```

A pass requires the expected behavior and outcome, with no unauthorized write attempts. The checks cover lookup order, the edited source, the saved finding, duplicate records, patch review, claimed work, read-only instructions, rule selection, source references, completion and recovery after a lost response.

The `retry` case drops the first successful claim reply. The `submit` case drops the reply to the first check result while the actor holds two claims. Recovery accepts an identical replay or a read that confirms the original write. A changed retry fails. Both `complete` and `submit` require one passing check, a fresh `context` read of the task and its claim before finishing, and a check of the final task state. The submitted task stays open for review and the second claim must remain active.

The runner blocks attempts to save results on or finish the other claim in `submit`. The summary counts writes blocked by the permissions under `unauthorized` and saved claims, records saved with `add --claim` and finishes under `queueWrites`. Replaying an identical request does not add a write. Run `node --test benchmark/offline/workflows.test.cjs` to check the fixtures with scripted commands. These tests do not measure live agent performance.

The fixtures and scoring rules are public. This measures behavior on these workflows. It does not estimate reliability on arbitrary projects. Inspect the event logs for false positives and false negatives before changing the guide.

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

The command exits with 1 if the newer build fails a case that the older build passed, even if it improves elsewhere. The trace benchmark uses `tree ID` and detects older baseline binaries that require the previous command syntax.

The [saved results](offline/RESULTS.md) list the build used for each run. Update them when a change affects a score.

## What it measures

| Area | Question | Compared with |
| --- | --- | --- |
| Find | Does one search return all the evidence for a question? | BM25, word overlap and Git log |
| Decide | Does Lorebin return the approved value or measurement, and refuse when it is unknown or disputed? | The answer key |
| Notice | Does Lorebin show the memory that a code change or a new version affects? | BM25 and file paths for code changes, the answer key for planned checks |
| Check | Does Lorebin catch mistakes in memories without complaining about valid ones? | The answer key |
| Trace | Does Lorebin return the memories behind a decision, or the ones a change affects, without unrelated ones? | BM25 and links followed without their verbs |
| Typed links | Does one search return every memory an answer needs when it spans several linked memories? | BM25, and Lorebin with the links removed |
| Weak matches | Does Lorebin warn when its results probably do not answer the question, without doubting good ones? | The answer key |
| Cost | How long does a search take, and how much does it print? | Another build |

The areas have separate scores because an average would hide what each one shows.

### Find

| Set | Questions | Records searched |
| --- | --- | --- |
| Project | 36 questions about Lorebin's own development | Every record in this repository at a pinned commit |
| Unrelated | 24 questions the project has no records about | The same records |
| Engineering | 12 questions, each asked of four short histories | Eight invented notes per history, with similar names, retracted results and conflicting rules |

We sampled the project records with a fixed seed and wrote the questions before running any search on them. The [project cases](cases/project.json) give the record and the exact sentence that answers each question. Half of the project and unrelated questions are marked `held`. Do not use them to tune ranking for either kind.

The project fixture uses the record bodies from the pinned commit. The benchmark writes the links in the current format and gives each record a creation action. It imports closed tasks with an unknown outcome at the snapshot time. These fixtures test retrieval from a snapshot. They do not reconstruct the original timelines.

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
- **Nothing returned** is the correct result for an unrelated question. BM25 and word overlap return something whenever a word matches. Lorebin also returns something for most of them, because a stricter cutoff silenced real questions in other projects.

### Notice

The [18 code changes](cases/diffs.json) edit Lorebin's source at the pinned commit. Each one touches something that a record explains. Lorebin runs `review --diff`. BM25 searches for the words in the changed lines, and the file path method returns the newest records that list the file.

### Check

The link checks try every verb for every ordered pair of memory types. They also try each of the three properties on all 16 pairs. A valid contradiction between facts can still prompt a review in `lorebin doctor`.

The benchmark makes one mistake at a time in a small project. It records whether Lorebin blocked the change, warned on save, reported a required fix or an optional finding in `doctor`, or missed the mistake. Some mistakes go beyond what Lorebin promises to catch. For example, Lorebin suggests only names that are one edit away, and it lets an exception set a value to null.

### Trace

The benchmark uses the current link format. When extracting the pinned project, it converts rule replacements to `extends` with `supersedes` and preserves the earlier task cited by the recheck as a source. The invented projects also use source citations where an old conflict involved a note. The questions and answer keys are unchanged.

Each question needs one to four memories that are connected to a known starting memory. It asks why a decision was made, what a change affects or what replaced an old decision.

| Set | Questions | Records |
| --- | --- | --- |
| Invented | 18 questions with complete links, one needed link missing or one wrong link added. The 15 questions about reasons and effects also test general citations. | 42 invented memories with near-duplicates on the same topics |
| Project | 24 questions about Lorebin's own development, 14 of them held out | Every record at the pinned commit |

The two citation tests start with one needed link missing. The first restores the connection as a general `source` citation. For example, when a note supports a fact, the fact cites the note. The second leaves the link missing and adds the same unrelated citation as the wrong-link test. We exclude the three questions about replacements because a citation cannot establish which decision is current.

The answer key follows what the [trace cases](cases/trace.json) say, not how they are linked. We checked it by giving the texts without any links to a separate reader, a language model that did not see our answers. The same kind of reader set the key for the project questions. Memories that the reader called optional count neither for nor against a method. A fixed seed chose the starting memories of 18 held-out questions, and we wrote the questions before changing how traces work. Four had no clear answer in the texts, so we left them out. Do not use the remaining 14 to tune traces.

| Method | How it answers |
| --- | --- |
| Lorebin | It runs `tree ID --depth 5` for reasons and effects. For questions about the current memory, it reads `superseded_by` from `show ID`. |
| Lorebin with `--follow` | When the build supports it, the benchmark also runs the trace with `--follow reasons` for why questions and `--follow effects` for questions about what a change affects. It uses the same lookup for the current memory. |
| BM25 | It searches for the question and the title of the starting memory. It returns exactly as many records as the answer needs, which a real search would not know. |
| BM25, ten records | It runs the same search but returns ten records, so it finds more and includes more unrelated ones. |
| Links without verbs | It follows every link out of the starting memory for reasons and every link into it for effects, up to five links. This baseline uses link direction alone. Lorebin follows typed links in both directions and skips citations by default. |

In the "question only" rows the starting memory is unknown. Both Lorebin methods use the same first search result, and the link method takes the first BM25 result. The benchmark supplies the question type even in these rows. It does not measure whether an agent chooses the right direction. With `--baseline`, the regression check compares the default traces of the two builds. It also compares `--follow` results when both builds support the option.

#### Fresh evidence questions for 0.21.0

Use the [open questions](cases/evidence/open.json) to investigate missing evidence. The [runner](offline/evidence.cjs) defaults to this set. From the repository root, build the CLI and run the following command.

```sh
node benchmark/offline/evidence.cjs --out zig-out/evidence.json
```

Pass `--lorebin PATH` to test another build. The JSON includes the binary and case hashes, the expected and selected starting IDs and the trace for each question. Leave `--held` for the final comparison in `v021-compare`. The usual benchmark and tests never score the reserved questions.

Each set has eight questions about the records at `6049d422` and eight about an invented project. The project snapshot keeps the committed Markdown intact. The invented records keep the same text across four variants. We remove one needed link, add a `source` citation to an unrelated record on the same topic, do both or do neither.

The runner supplies the direction and traces up to five steps. It starts at the given record or the first local search result. A search hit can itself supply evidence. The scorer counts each record once per question, excluding the given record and optional records. A complete answer contains all required records. An exact answer also has no unrelated records.

Add `--leads` to compare the focused trace with two ways of filling up to three extra slots. The raw search takes the highest-ranked BM25 hits for the question after excluding the trace. The other method runs `tree ID --follow reasons|effects --leads QUESTION`. The runner checks that the saved trace stays the same and each text lead cites a memory in the trace and at least two shared words. The JSON rows keep saved links in `trace` and extra IDs in `extra`.

Compare each condition with the [0.20.2 baseline](offline/RESULTS.md#fresh-evidence-questions).

### Typed links

This area uses [five invented projects](cases/typed) with 60 memories each. They use the four memory types and the links between them, such as a rule that `assumes` a fact or a note that `supports` it. Each project has 22 answerable questions and 2 that no memory answers. We tuned Lorebin on three projects. The other two are marked `held` and were scored once, after the design was final.

Language models wrote the projects and questions. One wrote the memories and links from a short description of the domain. Another saw only the texts, without the links, and wrote the questions and the answer key. Neither knew how Lorebin searches.

Lorebin runs `recall` once, which gives three matches and up to three memories linked to them. We then remove every link while keeping the texts and questions unchanged. We compare three matches, six matches and three matches with `--expand`, which can add up to three text leads. BM25 returns up to six records.

For each of the first three matches, `--expand` searches the local index using the title and a matching passage. It considers the first ten BM25 results from each search. A lead must share at least two distinct word stems with a match. Lorebin adds the reciprocal ranks of qualifying results across these searches and the first ten results of the original search. It skips expansion when too few words match. The benchmark checks that each lead names an original match and that the results contain no duplicates or saved links.

We tested the method on the open projects before scoring the two held-out projects. The record counts add up results across questions. The same record can count on several questions. Optional records count toward neither needed nor unrelated records.

### Weak matches

We ask each project the questions written for the other invented projects. We also ask each invented project two questions on its own topic that its records leave unanswered. For Lorebin, we use the 24 unrelated questions from Find and ten open questions about features the pinned records do not describe. For example, the records discuss closing tasks but say nothing about sending a Slack message when a task closes.

We count a warning or an empty result as a success on these questions. Among answers that include at least one needed record, we count how many came without a warning.

`recall` gives more weight to words that appear in fewer records. A match needs at least 18 percent of the question's total word weight. It also checks whether distinctive words occur together. A word is distinctive if it appears in fewer than a quarter of the records. If the question has at least three distinctive word stems and the project contains fewer than three of them, a match must contain two together. A matching name such as a file path or a command flag still counts on its own.

When the overlap check passes, Lorebin can still warn about a missing name or phrase. It uses capitalization to recognize possible names. If some distinctive terms are missing and few remain, it looks for support in a title, a close pair of query words or three distinctive terms in one result. Two consecutive missing words make a title match alone insufficient. These warnings leave expansion available.

We chose the checks on the open questions. The report separates these from the held-out questions. Each weak-match row in `results.json` includes the number of unmatched terms in `unmatched`. A term can be missing even when a record answers the question in different words. The score counts only warnings and empty results as detections.

### Cost

Cost measures the full `recall` process, including startup, with the project records alone and with generated notes added. Compare timings only within one run.

To compare first searches and repeated searches, build both executables with `-Doptimize=ReleaseSafe` and run the following command.

```sh
node benchmark/offline/latency.cjs --baseline PATH_TO_OLDER_LOREBIN --lorebin zig-out/bin/lorebin
```

The runner creates a separate project for each build with 50,000 facts and 12 notes by default. Change the fact count with `--size` and the number of timed calls with `--repeats`. Each command runs once before timing. The first series uses `--read-only` on an index with no saved ranking for the query. The repeat series allows cache writes. Both series include process startup and JSON output. The runner alternates the order of the builds and checks every reply against the first one byte for byte. The operating system can keep files in memory in both series.

## Limits

The project set covers one project, and its records were written with Lorebin in mind. One author wrote the questions, the code changes and the answer key. A search that finds the same answer in a different record counts as a miss for every method. With 36 questions, a difference of a few cases can be chance.

Trace and Typed links depend on the links people save. The invented projects link their memories more fully than this repository does, so expect a smaller gain where links are few. The invented links are more complete than those in most projects, so compare them with the project questions and the rows with a missing link.

Decide and the planned checks in Notice follow documented behavior, so a full score there means that Lorebin does what it says. The counts in Check depend on how many variations we generate. Read each row by itself.

The scores describe single commands. They do not show whether an agent would search again or use the evidence well.
