# benchmark

Can a fresh session recover an engineering decision, cite the right evidence and keep a correction after a restart? Test each ability separately. The same histories work with files, databases, search services and agents.

This directory is a standalone MIT-licensed package. Copy it anywhere and run the commands below from the copy. You need Node.js 20 or later. The built-in baselines and tests run offline with no dependencies, accounts or model calls.

## Run a comparison

```sh
node --test
node . check
mkdir runs
node . run rank recent --out runs/recent.json
node . run rank overlap --out runs/overlap.json
node . report runs/recent.json runs/overlap.json
```

`recent` returns the newest notes first. `overlap` counts distinct lowercase words shared with the question, splitting at non-letter and non-number characters. More recent notes win ties. Both save the notes in a JSON file. The [reference adapter](adapters/plain.cjs) implements the entire protocol.

Try persistence and a reader that always answers `unknown`. The latter establishes how often abstention alone earns credit.

```sh
node . run state recent --out runs/state.json
node . report runs/state.json
node . run answer abstain --context runs/overlap.json --out runs/reader.json
node . report runs/reader.json
```

### Try the engineering cases

The [engineering pack](packs/engineering.json) adds 12 questions with four histories of eight notes each. Cases include similar service names, measurements recorded under a different name, retracted results and decisions that apply to one region. Of the 48 histories, 36 have a numeric answer, three have conflicting rules and nine lack enough evidence.

```sh
pack=packs/engineering.json
node . check --pack "$pack"
node . run rank adapters/markdown.cjs --pack "$pack" --out markdown.json
node . run rank adapters/git.cjs --pack "$pack" --out git.json
node . report markdown.json git.json --pack "$pack"
```

The [Markdown adapter](adapters/markdown.cjs) writes one file per note and ranks files by word overlap. The [Git adapter](adapters/git.cjs) requires Git. It stores one note per commit and uses `git log --grep` to return the newest messages matching any whole query word after dropping common words. These tests compare specific search strategies. Changing the note order can change the results.

## What the tests measure

The standard pack contains 16 engineering questions. Each has four histories of five notes. We change one note at a time and keep the question fixed. The original, changed and distracting histories have numeric answers. The fourth history either lacks sufficient evidence or contains conflicting rules of equal authority. These 64 histories share 16 underlying problems.

| Track | Primary measure | What to inspect when it fails |
| --- | --- | --- |
| `rank` | The first three hits contain at least one complete set of supporting notes. | A useful first hit can still omit a second note that connects a run name to a measurement. |
| `answer` | The result is correct and cites exactly one accepted minimal set of sources. | Look at value accuracy, citations and whether the reader received the cited notes. |
| `state` | A fresh process recovers the exact expected set of notes after each of four writes. | Check the first write, duplicate delivery, correction and deletion separately. |

**Retrieval.** A search gets one question and up to three complete notes totaling 2,400 UTF-8 bytes of text. Count each note once. Keep the system's order. The 48 numeric and four conflict cases count toward retrieval. The first useful hit contributes 1, 1/2 or 1/3 to mean reciprocal rank (MRR). A miss contributes zero. The report separates questions requiring one note from those requiring several. The 12 cases with insufficient evidence get a separate empty-result count. Returning a related note can be useful on these cases.

**Answers.** The scorer checks integers in the requested units, `"unknown"` with no citations, or `"conflict"` with evidence for both sides. A correct value can earn value credit even when the citations fail. Citation order is irrelevant. Extra or duplicate citations fail exact support. Changed, distraction and gap pairs count only when both the original and the corresponding variant have correct values. Each pair type has 16 opportunities.

**Persistence.** The runner uses one sequence per question. It imports the original history, repeats one write with the same source ID, replaces that source with the changed text and deletes it. After each operation a new process reads the current contents. The scorer compares every source and text, including unrelated entries, ignoring order. This measures observable state. It cannot establish physical erasure, crash recovery or isolation between customers.

## Connect a system

Write an executable in any language. Pass its path as the adapter. The driver launches `.js`, `.cjs` and `.mjs` files with Node. Use `--target FILE` if the adapter wraps a local executable. The driver sets `MEMORY_TARGET` to its absolute path and records its SHA-256 digest.

```sh
node . run rank ./adapter --label candidate --out runs/new.json
```

Each case starts in an empty temporary working directory. Every operation runs in a new process in that same directory. The process reads one JSON object on stdin and returns one JSON object on stdout. Send diagnostics to stderr. Keep state in the working directory or allocate an isolated store for that case. The runner removes the directory afterward. The default time limit is 30 seconds for the entire case. Set `--timeout MS` to change it.

The runner sends the history before the question. It withholds case IDs, variants and expected results from the adapter. Use only the requests and the state saved during that case. The working directory and home directory are temporary. This is a trusted execution protocol. Adapters inherit other environment variables and can access files and the network. Only run code you trust. Clean up any external stores separately.

### Write and search

The first request supplies notes in chronological order. Each source is a positive integer local to this history. A repeated source replaces its previous text. Acknowledge only after the next process can read the result.

```json
{"protocol":"engineering-memory/1","mode":"rank","op":"put","events":[{"source":1,"text":"The service uses port 8100."}]}
```

```json
{"ok":true}
```

The next process sees the question. Return the IDs of the notes actually retrieved. Return an empty array when the search yields no notes.

```json
{"protocol":"engineering-memory/1","mode":"rank","op":"rank","question":"Which port does the service use?","limit":3,"maxBytes":2400}
```

```json
{"hits":[1]}
```

Use one lookup for the standard comparison. Report iterative searches, summaries and other strategies separately. The scorer checks the IDs and their original text sizes. The adapter is responsible for matching each ID to the complete text returned by the system.

### Answer or inspect

Every request has `protocol`, `mode` and `op`. The remaining fields depend on the operation. Implement only the tracks your system supports.

| Mode | Operation | Additional request fields | Example reply |
| --- | --- | --- | --- |
| `answer` | `put` | `events` | `{"ok":true}` |
| `answer` | `answer` | `question` and `instruction`, plus `events` for a controlled reader | `{"result":8100,"sources":[1]}` |
| `state` | `put` | `events` | `{"ok":true}` |
| `state` | `forget` | `source` | `{"ok":true}` |
| `state` | `inspect` | None | `{"events":[{"source":1,"text":"The service uses port 8100."}]}` |

The default answer track lets the system store and read the history itself. To isolate retrieval from reasoning, keep the same reader and instruction and change only what the driver supplies. With `--context` the reader receives a single `answer` request and no prior write.

- `--context empty` supplies no notes. This measures how much the reader can guess.

- `--context support` supplies the first accepted evidence set in the answer key. Treat this as a diagnostic control.

- `--context runs/overlap.json` supplies the notes returned by that recorded ranking, in order. The driver rejects an invalid or mismatched ranking.

The report separates cases where the reader received a complete evidence set from those where it lacked one. With enough evidence, it counts correct answers that cite exactly one accepted set of supplied notes. With insufficient evidence, it counts `unknown` answers with no citations. This second group includes both gaps in the history and retrieval misses. Abstaining on a retrieval miss still fails the end-to-end accuracy check.

A reply may include `"usage":{"input":100,"cached":40,"output":12}`. Input includes cached tokens. Report usage for every metered operation. The driver sums it across operations. A missing total for any case leaves the system total unavailable. Calls count adapter invocations. Timings include process startup. Read time covers only the final lookup or answer. Total time also includes ingestion.

### Try the optional model reader

The [reader adapter](adapters/reader.cjs) sends the question, selected notes and common instruction to the OpenAI API. It requires `OPENAI_API_KEY` and incurs usage charges. Only use it with data you can send to the provider.

```sh
node . run answer adapters/reader.cjs --context runs/overlap.json --label Retrieved --out runs/retrieved.json
node . run answer adapters/reader.cjs --context support --label Support --out runs/support.json
node . report runs/retrieved.json runs/support.json
```

The adapter makes one request per case to `gpt-5.4-nano-2026-03-17` with reasoning disabled and a 160-token output limit. It requests JSON and returns the model's values and citations unchanged. The report includes token counts and invalid replies. This measures a reader given fixed notes. It cannot show how an agent would search for more evidence.

## Bring existing predictions

Use JSON Lines when you cannot run a local adapter. Keep the question out of the ingestion step and start with a new store for each line. The exported IDs let you join results in any order. Keep the answer key outside the system being tested.

```sh
node . export > runs/questions.jsonl
node . score rank hits.jsonl --label imported --out runs/imported.json
node . report runs/imported.json
```

Each prediction needs the exported `id` and the fields for its track. Use `-` to read predictions from stdin. For example, a ranking row looks like `{"id":"0ca7d6dcb760","hits":[3,5,4]}`. An answer row has `result` and `sources` instead of `hits`. Use the same `--context` on export and scoring for a controlled reader. The external collector must deliver the exported packet unchanged.

`export --state` gives the four operations. For `score state` supply `snapshots` with keys `load`, `repeat`, `correct` and `forget`. Each value is the lowercase SHA-256 digest of the UTF-8 JSON array of `[source,text]` pairs sorted by numeric source, using compact `JSON.stringify` encoding. See [the snapshot function](grade.cjs).

Submit one row per case. Return the ID alone for a failed attempt. Missing, duplicate or unrecognized IDs reject the submission. A timeout, malformed reply or invalid prediction counts as an invalid case and remains in the denominator. The CLI exits 1 for invalid predictions or a failed regression gate and 2 for invalid commands or incompatible inputs.

## Compare changes and publish results

Give builds different labels. Keep the same track, cases, seed, limits, collection method, runner and scorer. The first run is the reference.

```sh
node . report runs/old.json runs/new.json --gate
node . report runs/old.json runs/new.json --format json > comparison.json
node . report runs/new.json --format markdown > results.md
node . report runs/new.json --format html > tables.html
node . report runs/new.json --format csv > cases.csv
```

The gate fails on any invalid case or lost check, even when gains elsewhere offset the loss. It checks first and complete retrieval, answer correctness and support, or each persistence step. The JSON report names each lost check. Empty results on insufficient histories and timings are diagnostics. No weighted overall score combines them.

Keep the run JSON files. They include raw predictions, case IDs, limits, hashes and available timing data. The report verifies the inputs and regrades the predictions. Checksums catch accidental changes. They do not authenticate the producer. Use the original scorer to recreate a historical report. To evaluate old predictions with a changed scorer, explicitly import their rows as a new study and keep the original archive.

Report counts and denominators alongside the controls. Publish the exact pack, adapter, settings and individual grades. Repeat nondeterministic runs and aggregate within each question before estimating uncertainty. Never treat four variants of one question as independent problems. Use new, withheld questions to assess generalization after tuning on the public pack.

## Add histories or increase scale

The [standard pack](packs/standard.json) contains all 16 questions. Pass `--pack FILE` to use a private JSON array in the same format, including when reporting. Keep published packs fixed and version new ones separately.

Each family has a unique `name`, a `question` and an ordered `history` of strings. The `base` key specifies `result` and 1-based `sources`. Each variant replaces one note using `source` and `text`. A `change` must produce a different number. A `noise` edit inherits the original answer and sources. A `gap` produces either insufficient evidence or a conflict. Use `alternatives` for other equally sufficient citation sets. Have another person check the meaning of each edit. The validator checks structure and budgets.

```sh
node . check --pack private.json
node . run rank overlap --extra 100 --seed 42 --out runs/large.json
```

`--extra` inserts up to 10,000 deterministic background notes per history. The seed fixes their text and positions across variants. The driver remaps all source IDs. This tests history length on the same questions. It adds no independent questions.

Adapters read a single JSON request from standard input. For requests over 64 KiB, the driver uses an open temporary file as standard input to avoid stalls when writing large requests to a pipe. The file has no directory entry by the time the adapter starts.
