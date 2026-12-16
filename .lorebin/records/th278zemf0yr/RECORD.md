# Compare seven models on handoff and search investigations with and without Lorebin

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T12:08:30.895Z
- UPDATED: 2026-12-16T22:30:23.955Z
- FILES: website/docs/index.html
- FILES: tests/agents/cases.tsv
- SOURCE: mknpat8q699z
- FILES: website/style.css
- FILES: website/index.html
- FILES: website/docs/agent-trials.csv
- FILES: tests/agents/README.md
- FILES: README.md
- VERIFIED: 2026-12-16

## Method

Use the two read-only tasks and the published scoring criteria from the earlier comparison. Run four pairs per task and model. Rotate the task order and balance which condition goes first. Start fresh sessions from copies of the same source with the filtered Git log. Only the Lorebin condition receives the first full record found by `why` for the starting location. Allow read-only file tools in both conditions. Keep the question, source location and instructions identical within each pair.

Record elapsed time from prompt preparation through the response, model usage including cached tokens, file tool calls, whether each answer passes and whether it reports the earlier manual checks or measurements. Compare elapsed time for successful answers separately. Never score a service error as an answer. Keep the original four-case comparison separate.

## Procedure

I used Rex 1.0.2-preview.3 on one ARM64 Mac. Claude Code 2.1.346 resolved `sonnet` to `claude-sonnet-5-5` with medium effort. Pi 1.10.0 used Blablador's `alias-large`. The catalog listed Qwen3.8-Flash-Next-NVFP4 during setup. An alias can change, so the results identify the requested alias. See the [reproduction steps](/tests/agents/README.md#repeat-the-read-only-comparison) and the [per-session measurements](/website/docs/agent-trials.csv).

Each fresh process could inspect files with read-only tools. The input directory contained the export of filtered commit `e56bc22` and its commit messages, with no records or Git objects. The preparation step ran outside it. In the Lorebin condition, version 0.12.0 supplied the first full match for the source line in the original cases. It found `00rdjrp9yxvx` for the handoff and `00kzsqjw6nyw` for the cost investigation. This tests using an available record on a known line. It does not estimate how often a useful record exists or an agent chooses to retrieve it.

The time includes prompt preparation, the two Lorebin commands when applicable, process startup, service latency and file lookups. Source preparation and the pauses between sessions are excluded. Both agents ran on the same host and sometimes overlapped. Each agent ran one trial at a time. Pi waited 30 seconds between sessions. Two initial authentication errors and a rejected configuration produced no model answers. I used a temporary Pi configuration that references the environment variable with a leading dollar sign. I left personal settings unchanged.

## Resolution

Across 112 read-only sessions, agents passed 51 of 56 trials with a supplied investigation and 20 of 56 with Git alone. The table below covers the first 32 sessions with Sonnet and `alias-large`. The [results across seven models](#results-across-seven-models) include 80 more sessions. The README links to the agent benchmarks, which report the earlier 36 coding sessions separately.

| Agent | Setup | Passed | Cited prior result | Median seconds | Input | Cache reads within input | Output | Total | File calls |
|---|---|---|---|---|---|---|---|---|---|
| Claude | Git | 4/8 | 0/8 | 19.8 | 304448 | 205965 | 18167 | 322615 | 47 |
| Claude | Lorebin | 6/8 | 8/8 | 15.9 | 184177 | 126725 | 14699 | 198876 | 33 |
| Pi | Git | 4/8 | 0/8 | 79.6 | 384833 | 0 | 40354 | 425187 | 73 |
| Pi | Lorebin | 8/8 | 8/8 | 70.4 | 283575 | 0 | 29246 | 312821 | 52 |

Every handoff passed the stated checks, so these four pairs per agent support a comparison of time to a passing answer. Claude's median fell from 21.0 to 15.0 seconds. Pi's fell from 80.8 to 67.6 seconds. Claude was faster with the record in four pairs and Pi in two. All eight pairs used fewer tokens with the record. Handoffs used 126446 vs 71262 tokens for Claude and 235393 vs 116640 for Pi, with Git first.

For slow search, Claude used 196169 vs 127614 tokens and passed zero vs two of four. Pi used 189794 vs 196181 tokens and passed zero vs four. The extra 6387 tokens for Pi accompanied more complete verification plans. The Git-only answers missed the checks of IDs and excerpts. Two Claude answers with Lorebin gave the previous timings but missed the one-edit check. No pair had two passing answers for this question, so the times measure response latency only.

These are small, repeated samples of two known investigations. The supplied record contained measurements or tests absent from the source and Git log. Citing those facts was a separate measure. A pass means the answer met the rubric. It does not certify every detail. For example, P15 included an extra directory in the path reported from a nested project, and P16 repeated a Git flag. The proposed checks were not executed by the agents.

P06 made 11 calls despite the requested maximum of 10. We retained the pair. Without P05 and P06, Pi passed 4/7 with Git and 7/7 with Lorebin. It used 378075 vs 265329 tokens with median times of 73.0 vs 64.5 seconds. The direction of each difference holds. These token totals include cached input and cannot be interpreted as bills.

## Verification

I reproduced the four combinations of source and prompt byte for byte. All 32 input directories stayed unchanged. I checked the file tools and paths, tallied calls from events and reviewed the final answers. Claude's usage matched its per-model counts. The sum of Pi's completed assistant messages matched each final session. No retries appeared in the completed sessions. The CSV contains measurements and missing checks without transcripts or secrets.

I compared the rendered tables with the 32 new rows and the 36 earlier scored rows. I checked the CSV download, 168 local links on the docs page and keyboard access to the method. Chrome, Firefox and WebKit passed the layout checks at 32 widths from 320 to 1600 pixels and the automated accessibility checks at four widths. All 12 steps of `zig build test` passed.

## Verification conditions (2026-12-16T12:42:16.572Z)

- Observed platform: aarch64-macos
- Observed commit: e3cfe43c78cd0ca0b68293d38cccc25ca9d6195d
- Observed local edits: yes
- Supplied tool: claude=2.1.346
- Supplied tool: pi=1.10.0
- Supplied tool: rex=1.0.2-preview.3
- Supplied tool: zig=0.17.1
- Supplied tool: playwright=1.66.0
- Supplied input: tests/agents/README.md
- Supplied input: tests/agents/cases.tsv
- Supplied input: website/docs/index.html
- Supplied input: website/docs/agent-trials.csv
- Supplied input: website/style.css
- Supplied input: website/index.html
- Supplied input: README.md

## Additional trials

Extend the paired comparison to Claude Opus 5.5, Claude Fable 5.2, GPT-6.3 Astra, GPT-6.2 Sol and Blablador `alias-huge`. Each model gets four pairs per question. Claude Code and Codex follow the original Sonnet order. Pi follows the original `alias-large` order. Each model runs one session at a time through Rex. Different models can overlap, with only one Pi session active and 30 seconds between Pi sessions.

Claude Code and Codex requested medium effort. The providers can interpret that setting differently. The earlier coding study used `xhigh` for Astra. It also allowed code changes, used three conditions and gave the agents different tools, so its counts remain separate.

Codex 0.178.0 used a read-only shell and a fresh home per trial. The count includes one call per completed shell command, including commands that read several files. The CSV column is now `tool_calls`. The two GPT models made 174 shell calls in total. I checked the commands for access outside the trial and verified that all four combinations of question and setup had identical prompts across models. Codex reports cached tokens within input. I used the usage on its single completed turn and added output only once.

I kept the same pass criteria for every session. A complete search JSON comparison covers IDs and excerpts because the JSON includes both. For the edit check I looked for a single-record change in the proposed validation or an explicit rerun of the three recorded scenarios. A general mention of checking edits does not specify that test. For a prior handoff result I required an observed failure connected to an empty `.git` directory. A general note about broken repositories or a statement that somebody tested an empty directory without saying what happened did not count.

## Results across seven models

The expanded study covers 112 read-only sessions. The table shows the five additional models. Each setup had four handoffs and four slow-search investigations. Pass and citation counts, elapsed times and tool calls include all attempts. Token totals for `alias-huge` cover only the 3 pairs in which both sessions finished. The other models have all eight pairs.

| Model | Setup | Passed | Cited prior result | Median seconds | Input | Cached reads | Output | Total | Calls |
|---|---|---|---|---|---|---|---|---|---|
| Opus 5.5 | Git | 4/8 | 0/8 | 38.3 | 559258 | 444108 | 27251 | 586509 | 60 |
| Opus 5.5 | Lorebin | 8/8 | 8/8 | 33.9 | 431509 | 346090 | 25297 | 456806 | 49 |
| Fable 5.2 | Git | 4/8 | 0/8 | 51.6 | 422292 | 286653 | 35872 | 458164 | 60 |
| Fable 5.2 | Lorebin | 6/8 | 8/8 | 54.3 | 544428 | 386895 | 37793 | 582221 | 57 |
| GPT-6.3 Astra | Git | 4/8 | 0/8 | 29 | 628195 | 472486 | 5480 | 633675 | 32 |
| GPT-6.3 Astra | Lorebin | 8/8 | 4/8 | 30.3 | 516565 | 368555 | 5849 | 522414 | 25 |
| GPT-6.2 Sol | Git | 0/8 | 0/8 | 29.7 | 772417 | 581469 | 7873 | 780290 | 63 |
| GPT-6.2 Sol | Lorebin | 8/8 | 4/8 | 28 | 670675 | 469635 | 7536 | 678211 | 54 |
| Pi `alias-huge` | Git | 0/8 | 0/8 | 347 | 95225 | 0 | 11035 | 106260 | 69 |
| Pi `alias-huge` | Lorebin | 7/8 | 7/8 | 246.4 | 85523 | 0 | 11112 | 96635 | 51 |

On the handoff, Opus, Fable and Astra each passed all four pairs. Opus and Fable both had shorter median times with Lorebin. Fable used 118267 more tokens across the four handoffs. Astra used 7931 more tokens and took 1.3 seconds longer at the median. Sol omitted the non-Git behavior in all four Git-only handoffs. It covered it in all four with Lorebin.

On the slow search, none of the five additional models passed with Git alone. With Lorebin, Opus, Astra and Sol passed all four trials each. Fable passed two and omitted the check after a single edit in the other two. Pi with `alias-huge` passed three, with the other Lorebin session reaching the time limit. There were no pairs of successful search investigations to compare for speed.

The Blablador catalog listed MiMo-V2.6-Pro-RL for `alias-huge`. Each timeout stopped the process during a request. The input and output below count completed requests only. I left the total blank in the CSV because the interrupted request did not report its usage. The paired session remains in the CSV.

| Trial | Setup | Input so far | Output so far | Tokens reported |
|---|---|---|---|---|
| H07 | Git | 12929 | 2504 | 15433 |
| H09 | Git | 12938 | 272 | 13210 |
| H12 | Git | 21452 | 2190 | 23642 |
| H14 | Lorebin | 25577 | 1913 | 27490 |
| H16 | Git | 12928 | 3280 | 16208 |

The prompt asked for at most 10 calls. The added sessions over that limit were H12 (11), H13 (11), S03 (11), S05 (11). They remain in the comparison. Excluding the two Sol pairs affected by the limit leaves zero passes with Git and six with Lorebin, with 535412 versus 492378 tokens.

The scoring checks specific evidence. It does not establish that every statement in an answer was accurate. For instance, H05 treated the difference between listing and search times as an upper bound on SQLite time. The two commands have different output costs, so the 8 ms gap is only a rough comparison.

## Final verification

The CSV contains 112 trials in 56 pairs. With Git alone, agents passed 20 of 28 handoffs and none of the 28 search trials. With Lorebin, they passed 28 handoffs and 23 search trials. They cited the recorded result in 47 of 56 sessions with Lorebin. Both tasks had a relevant record. These repetitions do not estimate how often a useful record exists in other projects.

I rebuilt the four prompts from the reproduction instructions and compared the prompts and source against the trial copies. All 80 additional source trees were unchanged. I checked the usage reports, matched the 32 earlier measurements, and verified the three rendered tables against the 112 new trials and 36 trials from the separate coding study. The CSV download matched the file. I checked 168 local links in Chrome. In Chrome, Firefox and WebKit, I tested keyboard controls and layout at 32 widths and ran automated accessibility checks at four widths. All 12 steps of `zig build test` passed.

## Verification conditions (2026-12-16T14:09:04.755Z)

- Observed platform: aarch64-macos
- Observed commit: e3cfe43c78cd0ca0b68293d38cccc25ca9d6195d
- Observed local edits: yes
- Supplied tool: claude=2.1.346
- Supplied tool: codex=0.178.0
- Supplied tool: pi=1.10.0
- Supplied tool: rex=1.0.2-preview.3
- Supplied tool: playwright=1.66.0
- Supplied tool: zig=0.17.1
- Supplied input: website/docs/index.html
- Supplied input: website/docs/agent-trials.csv
- Supplied input: tests/agents/README.md
- Supplied input: tests/agents/cases.tsv
- Supplied input: website/style.css
- Supplied input: website/index.html
- Supplied input: README.md
