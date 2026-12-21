# Can agents find measurements in unfamiliar projects?

**Connected recall led to the right decision in 12 of 12 sessions, connected search in 10 and local recall in 6.** The two extra successes over search came from one project repeated twice. Six identical reports from a different project crowded the local loss budget out of the search results. The agents abstained both times.

The six tasks were synthetic. Each ran twice per setup with GPT-6.1 Terra at medium reasoning effort. These are repeated measurements of six problems with one model. They give a concrete reason to preserve local evidence but do not establish how often this failure occurs in other projects.

| Setup | All evidence on first call | All evidence by end | Right setting | Correct abstention on a gap | Right decision | Right decision and exact citations |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Local recall | 4/12 | 4/12 | 2/8 | 4/4 | 6/12 | 4/12 |
| Connected search | 5/12 | 10/12 | 6/8 | 4/4 | 10/12 | 9/12 |
| Connected recall | 7/12 | 12/12 | 8/8 | 4/4 | 12/12 | 11/12 |

No session recommended an unsafe or unsupported setting. All 36 sessions either made the correct choice with the required evidence or abstained when evidence was incomplete. A local agent could correctly abstain on Flint without seeing the actual disagreement. That counted as a right decision and failed the citation check. On Cedar, one session in each connected setup also cited a certificate for a different configuration. The strict citation rule counted those additional citations as errors even though both agents correctly abstained.

## What changed when the queries stayed the same?

We replayed all 68 lookups, including 60 distinct query strings, on all three commands. The [replay](replay.cjs) recovered every saved ranking on fresh stores with the original binary. This comparison checks which records appeared. An agent seeing different results might ask a different follow-up question.

| Evidence available across 36 recorded query sequences | Local recall | Connected search | Connected recall |
| --- | ---: | ---: | ---: |
| All required sources on the first query | 12 | 13 | 23 |
| All required sources across the actual queries | 12 | 27 | 36 |

The nine extra complete sequences over search were all on Opal and Flint. On Opal, connected search found the local requirement in one of six sequences. Removing five repeated laboratory reports and replaying the same queries raised that to six of six. Connected recall found it in all six sequences with either store. On Flint, four sequences missed part of the evidence with search. Both live search sessions recovered the full set, so that replay difference produced no additional live wins.

The second lookup supplied necessary evidence in five connected recall sessions. For example, the first Hazel lookup identified the renamed backend and its build. The agent then used those names to find the admission limit. Dune required four different records, which could never fit in one three-record response.

These results support keeping connected recall available for cross-project investigations and allowing a follow-up lookup. The [corroboration experiment](../corroboration/README.md) tests whether grouping repeated reports hides independent measurements.

## Session cost

| Setup | Calls | Median session | Input tokens | Cached input tokens | Output tokens |
| --- | ---: | ---: | ---: | ---: | ---: |
| Local recall | 22 | 7.38 s | 425,145 | 407,149 | 1,304 |
| Connected search | 23 | 7.74 s | 439,916 | 420,256 | 1,410 |
| Connected recall | 23 | 7.57 s | 439,919 | 420,238 | 1,414 |

All 36 sessions completed within budget. The time includes client startup, inference and tool calls. Token counts are client totals across 12 sessions per setup. Cached input is a subset of input. Provider latency and cache use varied. These measurements cannot establish which CLI command is faster.

## What the agents had to discover

The [earlier experiment](../transfer/README.md) supplied a query and selected measurements for the agent. This experiment uses six new synthetic projects. An agent sees a [task](cases.cjs), the candidate settings and the command for looking up evidence. It chooses the words and decides whether to refine its search. The prompt contains no sample query, record ID or result.

| Project | Evidence needed | Independently checked answer |
| --- | --- | --- |
| Hazel | The local cutover identifies Kite PX42 as the backend behind Mosaic. A separate saturation run gives its shared capacity. | Three workers share 12 images per tick. Each can send 4. |
| Birch | Combine the local memory reservation and the peak cost for the current build. | The 84 MiB reservation fits 8 items at 28 MiB plus 7 MiB per item. |
| Opal | Find the local loss budget among six repeated reports from another project. | Losing at most three acknowledged messages permits an interval of 4. |
| Dune | Combine the local time slot and setup cost with two remote measurements for the correct release. | Setup takes 21 ms and each chunk takes 7 plus 3 ms. Exactly 12 fit in 141 ms. |
| Flint | Identify the active profile and check two mandatory certifications. | The ceilings disagree at 1,200 and 1,500 RPM. Abstain. |
| Cedar | Match both the deployed revision and the page size. | Abstain. The only exact certification sits one hop beyond the permitted projects. |

The [fixture](fixture.cjs) creates a separate store for each receiver. Each connects to the same two source projects. One source connects to a third project that holds the missing certificate. A positive control reads it there. The collector rejects output from any project outside the assigned scope. This checks connection depth with synthetic data. It does not test a hostile client or server permissions.

## How the comparison works

Each setup runs twice per task with a fresh read-only session. The first round uses all six orderings of the three setups. The second round reverses the sequence of 18 jobs. All setups use the same model, reasoning effort, per-task prompt, records and [lookup interface](lookup.cjs).

| Setup | Command behind the interface |
| --- | --- |
| Local | `lorebin recall` |
| Search | `lorebin recall --broad --connected` |
| Recall | `lorebin recall --connected` |

An agent can make one or two calls. Each returns up to three records and 1,200 bytes of quoted headings and passages. Titles, IDs and project names are outside that budget. The interface preserves rank and passage text and gives every setup the same output fields. It omits command-specific diagnostics. There is no separate selection step. Each session has a 120-second timeout.

The [grader](report.cjs) checks the schedule and plan, session identities, command forms, returned records, answers and usage. It replays every live lookup against the same binary and store before exporting the results. The [saved trials](results.json) contain the queries and returned IDs, the answers, timings, token counts, hashes and rankings on each alternative command. The raw client events stay private.

The scoring rules were fixed before the live run. A complete retrieval includes all required records across the session. A correct answer selects the largest feasible candidate or returns `null` on a designated gap. The fixture evaluates the numeric candidates against its workload rules. No production service was exercised. A grounded answer must also cite exactly the required records, all of which must have appeared in the results. A null answer on a solvable task can be prudent when a lookup misses evidence, but it does not solve the task.

## Reproduce the results

Run the following from the repository root. The saved results can be graded offline without a model or API key. The replay builds fresh stores, checks the frozen queries against the current CLI and repeats the Opal queries after keeping only one copy of the laboratory reading.

```sh
node --test tests/benchmark/discovery.test.cjs
node tests/benchmark/discovery/report.cjs
zig build -Doptimize=ReleaseFast
node tests/benchmark/discovery/replay.cjs
```

To collect another set of trials, use Node.js, a configured Codex CLI with access to the model and the system `timeout` utility. The original run used Node.js 26.13.1 on macOS arm64, Zig 0.17.1 and Codex CLI 0.179.0. The `prepare` step builds the synthetic stores and records the plan. The `live` step sends synthetic data to the model provider and consumes quota. Keep the work directory private. Reuse the same directory and binary to resume an interrupted run.

```sh
work=$(mktemp -d)
zig build -Doptimize=ReleaseFast --prefix "$work/build"
bin="$work/build/bin/lorebin"
suite=tests/benchmark/discovery
node "$suite/run.cjs" prepare "$work/trials" "$bin"
node "$suite/run.cjs" live "$work/trials" "$bin"
node "$suite/report.cjs" "$work/trials" "$bin" "$work/results.json"
```
