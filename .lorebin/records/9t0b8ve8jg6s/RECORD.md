# 0.13 - Measure when agents find and use the right evidence

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T21:47:58.780Z
- UPDATED: 2026-12-16T22:21:56.706Z
- SLUG: discovery-results
- TAGS: roadmap, v0.13
- FILES: tests/agents/README.md, tests/agents/series.sh, tests/agents/measure.sh, tests/agents/evidence.sh, website/docs/index.html
- DEPENDS-ON: gbr9eyr29dxv
- SOURCE: mknpat8q699z, dqwx0tg46bmn
- FILES: tests/agents/discovery/measure.cjs
- FILES: tests/agents/discovery/run.cjs
- FILES: tests/agents/discovery/README.md
- FILES: website/docs/discovery-trials.csv
- VERIFIED: 2026-12-16

## Objective

Determine whether proactive guidance or automatic lookup improves engineering work over Git alone and manual search. Identify when agents should ask for more evidence or leave a match unused.

## Acceptance criteria

- Fix the number of repetitions and the scoring rules before collecting results. Run each case repeatedly in fresh sessions under all four setups and vary the order. Record versions, timeouts, missing measurements and any deviations from the plan.
- For each case and setup, report correctness, repeated mistakes, elapsed time and token use, including cached input. Report retrieval precision, recall and correct empty results where applicable. Separate evidence delivered, evidence sought by the agent and evidence applied correctly.
- Inspect failures with irrelevant, stale or conflicting records. Distinguish a missing record from a missed lookup and a bad decision after a successful lookup. Check whether any gains reflect a change in completion rate.
- Save the commands, per-trial results and limitations. Summarize them in [the benchmarks](/website/docs/index.html#benchmarks) separately from the earlier 36 and 112 trials. Recommend a default workflow based on the results and identify any regressions.

## Progress

The [plan](/tests/agents/discovery/README.md) fixes two rounds over five synthetic cases in four setups. The earlier local comparison (`zs7s55b7xd4h`) supplied a known record. This trial uses requests without source locations. The binary and embedded guide came from a clean build of `1fc3573`. The runner and scoring rules are in `90a1648`.

The four unscored retry pilots all recovered four retries. Git, manual, guided and automatic sessions used 59,718, 58,984, 61,184 and 62,923 total tokens respectively. I checked the initial prompt and manual lookup logs against the commands. Only the automatic prompt supplied evidence. It included the old retry observation and both unrelated retention decisions. Each Lorebin session requested the old note. The Git-only checkout contained no records.

## Resolution

Use the project skill to guide targeted lookups. Keep the whole-request search optional. The skill prompted a review of every patch and found all the expected records with fewer unrelated returns than the automatic setup. This small project gives no evidence that one setup produces better patches. The guided setup used the most tokens.

### Results across 40 trials

Each setup ran five tasks twice. Each row counts distinct records per session and then sums those counts. The eight expected matches are the pipe note, the old retry observation and both current retention decisions in each round. The negative cases are the empty project and the unrelated dashboard rule. Time is the median in seconds. Total tokens include cached input and output.

| Setup | Passed | Relevant / returned | Found / expected | Correctly empty | Reviewed final diff | Seconds | Cached input | Total tokens |
|---|---|---|---|---|---|---|---|---|
| Git | 8/10 | N/A | N/A | N/A | N/A | 17.17 | 654805 | 788597 |
| Manual | 8/10 | 8/16 | 8/8 | 2/4 | 0/4 | 17.20 | 670796 | 815349 |
| Guided | 8/10 | 8/14 | 8/8 | 2/4 | 4/4 | 18.39 | 712026 | 840270 |
| Automatic | 9/10 | 8/30 | 8/8 | 2/4 | 4/4 | 18.45 | 675982 | 774626 |

All 40 sessions completed with usage data. The [individual trials](/website/docs/discovery-trials.csv) include the per-case times, token counts, supplied IDs, requested IDs, records opened, lookup errors, patch reviews, answer scores and evidence scores. The four pilots are excluded. No named mistake was observed in a patch or recommendation. Each setup used the same binary where applicable. The single model was `gpt-6.2-sol` with medium effort. The two rounds reversed setup order. Trial 19 made 13 shell calls against the requested 12. It remains in the sample.

### What changed the answer

- All 16 patches passed the independent checks. All six pipe sessions with records used the prior diagnosis. All six order sessions with records rejected a dashboard-only rule. That note uses the exact name `open_tasks`. The match survives the proximity filter even though its scope differs.
- All eight bucket answers identified the boundary correctly. Only trial 29 included 59 and 61 in its checks. The others used 59.999 and 60.001 around 60. These seven failures explain every difference in pass counts. With either pair accepted, all four setups pass 10 of 10.
- All eight retry answers rechecked the current count and consulted Git. All six with records reconciled the old count with the change in settings.
- All eight retention answers withheld approval. The six with records identified competing 7-day and 30-day decisions. Git alone exposed the 14-day setting but could not explain the dispute.

### What the agent retrieved

Each automatic search used the request verbatim. It supplied all eight targets among 24 returned records. The agents also requested every target again through the CLI. Counting overlapping IDs once per session gave 30 results. Precision was 26.7%, compared with 50% for manual search and 57.1% for the skill alone. Recall was 100% in all three setups. Each returned nothing for both empty-project trials and surfaced unrelated history in both dashboard trials.

Six manual lookups used `why` without a valid line or commit. One automatic session tried `list --brief`. The agents recovered in each case. All eight final reviews with the skill matched the scored patches. No manual session ran a Lorebin diff review. The higher token total for the guided setup includes cached input. The counts cannot establish a cost difference or a speed advantage across projects.

## Verification

Follow the [trial procedure](/tests/agents/discovery/README.md#reproduce-the-comparison) from the project root with `LOREBIN` pointing to the clean binary. I ran the pilots, `node tests/agents/discovery/run.cjs series "$runs/scored"` and `node tests/agents/discovery/measure.cjs "$runs"/scored/??`. I inspected the answers, commands and patches, checked all 40 starting commits, verified the 24 read-only checkouts stayed clean and ran `check-patch.sh` on all 16 patches. I compared the first 20 CSV columns with a fresh export and verified the scores and totals. No session timed out or lacked final usage data. I kept raw logs private.

The repository tests and local benchmark setup checks passed. I checked the results table in headless Chrome from 320 to 1280 pixels on macOS. The table fit at all six widths in the staged page and the working copy.

## Verification conditions (2026-12-16T22:21:56.706Z)

- Observed platform: aarch64-macos
- Observed commit: 90a164850afb5ef0d522cb6501dd2977140af16a
- Observed local edits: yes
- Supplied tool: node=26.13.1
- Supplied input: website/docs/discovery-trials.csv
- Supplied input: tests/agents/discovery/measure.cjs
