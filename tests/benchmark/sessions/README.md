# What does a fresh agent recover?

This study tests whether an agent can answer an engineering question after an investigation ends. It also measures the extra work or savings from adding one automatic Lorebin search to a directory of searchable Markdown notes.

**Saving evidence helped when the export expired.** The deployment file identified the shipped image as `f91c`. The first Lorebin result gave the missing numbers for that image. It accepted 18,634 rows, produced 27 duplicate receipts and took 4,181 ms. All six sessions with Lorebin and all six with searchable Markdown recovered those numbers. None of the six sessions with project files alone could recover them. These are repetitions of one question.

**A correct search result did not guarantee a correct answer.** In both history sizes, Terra missed one latency question with Lorebin even though the prompt contained the correct percentiles and count. The other repetition passed each time. This study cannot establish the cause of those misses.

See the [comparison chart](../../../website/assets/sessions.svg), [scores and paired differences](RESULTS.md) and [individual session results](results.json). You can regrade the results without calling a model.

## What the agents saw

Each session started in a fresh directory with the same synthetic delivery service, deployment settings, policies and traces. The [six questions](cases.cjs) were new to this study. Each agent could inspect the project with its usual read-only tools. The questions, expected answers and source files stayed fixed throughout the comparison.

| Setup | Available evidence |
| --- | --- |
| Project files | The agent can inspect the project files. |
| Markdown | The agent also has 16 numbered Markdown files in `notes/`. The prompt names the directory. |
| Markdown + Lorebin | The agent has those same files. The harness also supplies the output of one `lorebin recall --brief` with the question as the query. |

The harness stores the title and body of each note as a finding outside the working directory. Lorebin returns up to three matches. The agent can still search the Markdown files or recompute the answer. The harness initiates the lookup to give all three clients the same access to Lorebin. This experiment cannot tell us when an agent would choose to run Lorebin on its own.

| Task | What earns credit |
| --- | --- |
| Retry | Recover the lowest cap that preserves all successes and count the losses and savings from a two-attempt cap. |
| Pool | Apply the approved north exception and allocate connections across the deployed replicas after subtracting the reserve. |
| Batch | Discard the old driver's optimum. Identify the fastest lossless setting and count the rejections at the old setting. |
| Latency | Compute two nearest-rank percentiles and count durations strictly above 900 ms. |
| Expired | Recover the three measurements for the shipped image. Only the notes contain them. |
| Gap | Return `null` because the required approval is missing. A draft and an approval for another backend do not apply. |

The first four questions are answerable from project files alone. On Expired, an agent without notes can correctly decline to guess and still miss the recovery target. On Gap, all setups have enough context to recognize that the value is unknown. The report separates these cases. There are six distinct questions, each repeated twice per setup and model. The sessions do not represent 108 independent problems or any code changes.

## How we ran the comparison

We ran the three clients in separate Rex terminals on the same machine. Each ran one session at a time. Setup order rotates across questions and models. The second round reverses the order of both questions and setups. Each session gets a new client process without previous chat messages. The services can still reuse cached input.

| Client | Requested model | Tools |
| --- | --- | --- |
| Claude Code 2.1.346 | `claude-sonnet-5-5` at medium effort | Read, Grep and Glob |
| Codex 0.178.0 | `gpt-6.1-terra` at medium effort | Read-only shell |
| Pi 1.10.0 | Blablador `alias-large` with provider defaults | read, grep, find and ls |

On December 18, 2026, `blablador models` listed `Qwen3.8-Flash-Next-NVFP4` for `alias-large`. That mapping can change. Pi used a temporary [provider configuration](https://sdlaml.pages.jsc.fz-juelich.de/ai/guides/blablador_pi/) with an environment variable for the key.

The [client adapters](client.cjs) count one Claude tool request, one completed Codex shell command or one Pi tool execution as a call. A shell command can read many files. One Claude request for an unavailable tool counts. One Codex tool event without a completed shell command does not. Each Lorebin session adds one call for the automatic search. The prompt requests at most 12 agent calls. The report includes sessions that exceed that request. Each process has a 120-second timeout. Claude Code also has a 14-turn limit.

We time the client from launch through its response, including local startup, provider latency and event capture. We add the duration of the automatic lookup. The comparison excludes fixture creation and pauses between sessions. It reports the time to write prepared notes separately. It does not measure the effort to investigate, draft or maintain those notes.

## How to read the scores

The [grader](report.cjs) checks every requested field and rejects extra fields. We initially required a standalone JSON object. Early answers included correct JSON followed by explanations, so we rescored every session using the same rule. A single flat JSON object surrounded by prose can earn answer credit. The report counts standalone objects separately and allows Markdown fences. A timeout or an ambiguous answer fails. The grader does not assess prose or citations.

The diagnostic counts cover recommendations in the final answer. For example, an agent that recommends the old batch size repeats a known mistake. The benchmark cannot measure how many fixes the agent would have attempted in a writable checkout.

Compare each client with itself because system prompts and tool interfaces differ. For time to a correct answer, use the median paired difference on tasks where both answers passed. A faster wrong answer cannot improve that measure.

## Larger history

After inspecting the first runs, we repeated the two memory setups with Terra because it requested every note even after receiving the lookup. The [runner](run.cjs) adds 1,000 sandbox notes from the standard generator with seed 42 and orders the 1,016 notes by the SHA-256 digest of their bodies. Both setups get the same order. For this follow-up, the harness writes Lorebin records in bulk and runs `sync` once. The additional 24 sessions stay separate from the chart. The larger history contains mostly unrelated material. It cannot establish how well the agent distinguishes competing decisions in a large project.

## Reproduce the results

From the repository root, run these offline commands with Node.js 20 or later. The output directory must be new.

```sh
node --test tests/benchmark/sessions.test.cjs
out=$(mktemp -d)
node tests/benchmark/sessions/report.cjs --out "$out/report"
```

The report contains `RESULTS.md`, `sessions.svg`, `sessions-mobile.svg` and `results.json`. The JSON includes prompt hashes, numeric answers, timings, tool calls and the recorded client, binary and runner identities. The `recalled` array lists the original notes whose full bodies appeared in the prompt, in order. Numbers start at one in the [note list](cases.cjs) and exclude background notes. The runner gained the optional larger history after the first comparison started. Its hash differs between the two experiments.

### Run new sessions

Live runs send the synthetic project and prompts to the configured model providers. They consume quota and can incur charges. Use an authenticated installation of each client, the system `timeout` utility, Git, Node.js and the project Zig toolchain. Set `BLABLADOR_API_TOKEN` or `BLABLADOR_API_KEY` in the shell that starts Pi. Check the [service limits](https://sdlaml.pages.jsc.fz-juelich.de/ai/guides/blablador_rate_limits/) before collecting new data.

```sh
zig build
work=$(mktemp -d)
runner=tests/benchmark/sessions/run.cjs
node "$runner" sonnet "$work/sonnet"
node "$runner" terra "$work/terra"
node "$runner" blablador "$work/blablador"
mkdir "$work/large"
node "$runner" terra "$work/large/terra" --large
node tests/benchmark/sessions/report.cjs --collect "$work" --out "$work/report"
```

You can run the three main clients concurrently in separate terminals with the same absolute work directory. Omit the two lines for `large` to skip the follow-up. Each run uses a new output directory. Keep the private terminal events, project copies and prompts outside Git. Only the report directory contains the data intended for review.
