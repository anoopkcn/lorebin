# 0.12 - Measure whether automatic retrieval prevents repeated mistakes

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:53.548Z
- UPDATED: 2026-12-16T04:59:12.320Z
- SLUG: agent-results
- TAGS: roadmap
- FILES: tests/skill.sh, tests/ranking.sh, skills/lorebin/SKILL.md
- DEPENDS-ON: nwz193t4g55g
- SOURCE: gz3crnw7vg0y, k35zp617errb
- SOURCE: 21sxdh72g88y
- TAGS: v0.12
- FILES: src/identifiers.zig
- FILES: src/why.zig
- FILES: tests/agents/README.md
- FILES: tests/agents/run.sh
- FILES: tests/agents/series.sh
- FILES: tests/agents/measure.sh
- FILES: tests/agents/check-reverse.sh
- FILES: tests/agents/lookup.sh
- FILES: tests/agents/check.sh
- FILES: tests/agents/prepare.sh
- FILES: tests/agents/prompt.sh
- FILES: CONTRIBUTING.md
- FILES: website/docs/index.html
- FILES: tests/agents/evidence.sh
- FILES: tests/agents/cases.tsv
- FILES: tests/agents/check-output.sh
- VERIFIED: 2026-12-16

## Objective

Run the same problems in fresh sessions under all three conditions. Determine where supplying evidence from source locations and diffs improves the work, and where it adds noise.

## Acceptance criteria

- Use a reproducible agent workflow to provide relevant evidence at the start of editing and before review. Verify which records reached each session. Keep the source-only group isolated from Lorebin.
- Repeat each condition and vary run order. Report correctness, repeated mistakes, time and token use per case with the versions, number of trials and missing measurements.
- Count the context Lorebin adds across each session, including instructions, search results, misses and follow-up reads. Distinguish token estimates from measured counts.
- Inspect regressions and false positives, including the case without evidence. Save the findings in a task or note and state what the sample supports. Record concrete follow-ups for failures.

## Findings

The unmodified `why` returned no evidence at all four locations. [jv2prczep673](../jv2prczep673/RECORD.md) explains the missing Git links and text matches. The candidate matched the three expected records by their dotted calls or quoted Git command and returned no match for the reverse flag. I kept the original cases, expected records, prompts and scoring rules. The automatic condition adds the source passage to the prompt and requests a diff review after edits.

### Three-session pilot

All three agents preserved redirected output and silenced closed pipes. They all chose 0 for a closed pipe, which failed two of the five checks. The historical fix used 1. Neither the task wording nor the open investigation specified that choice. I counted this as one status mismatch per session and kept it separate from visible output problems.

| Condition | Passed checks | Elapsed | Input | Cached input | Output | Total | Estimated extra context |
|---|---|---|---|---|---|---|---|
| Git | 3/5 | 286 s | 961,657 | 909,745 | 9,474 | 971,131 | 0 |
| Search | 3/5 | 315 s | 778,679 | 730,973 | 11,308 | 789,987 | 546 |
| Automatic | 3/5 | 259 s | 736,403 | 687,820 | 10,015 | 746,418 | 2,891 |

The search and automatic sessions both opened the pre-fix report `006jy5vvmyyf`. The automatic session also received the passage on line 21 at the start. Its two diff reviews included the report and two unrelated matches. Each patch passed its own tests. I switched the tested binary back to the original for regular-file capture and pipe output separately. Each patch's tests failed in both runs. These pilot sessions are separate from the 36 trials.

## Resolution

Automatic retrieval and manual search each passed 9 of 12 trials. Git alone passed 7 of 12. Records helped with a specific detail in the handoff. Automatic retrieval showed no further gain in correctness over search. It used 18.5% fewer total tokens and 12.3% fewer uncached input tokens than search in this sample. We saw no reduction in repeated mistakes.

### Results across 36 trials

Each condition covered four cases three times. The time column gives median seconds per session. Token columns give sums across 12 sessions. Cached input is part of input. Total tokens equal input plus output. The last column estimates how many tokens Lorebin supplied directly. Adding that estimate to the measured totals would count the same context twice.

| Condition | Passed | Mistakes | Seconds | Input | Cached input | Uncached input | Output | Total | Estimated extra context |
|---|---|---|---|---|---|---|---|---|---|
| Git | 7/12 | 2 | 217.5 | 8,567,107 | 8,043,277 | 523,830 | 83,599 | 8,650,706 | 0 |
| Search | 9/12 | 3 | 234 | 8,544,589 | 8,033,102 | 511,487 | 90,749 | 8,635,338 | 12,813 |
| Automatic | 9/12 | 3 | 174 | 6,965,454 | 6,517,129 | 448,325 | 73,634 | 7,039,088 | 20,026 |

### Results by case

The counts cover all three trials in each row. Time and token columns give medians per trial. [Individual trials](trials.tsv) include setup time, command counts, reasoning tokens within output, lookup counts and each trial's outcome. [Lookup results](lookups.tsv) give response sizes and IDs in the order each session received them. The pilot rows `p1a`, `p2` and `p3` are separate from trials `01` through `36`. The [earlier two-session pilot](../nwz193t4g55g/RECORD.md) is also separate.

| Case | Condition | Passed | Mistakes | Seconds | Total tokens | Uncached input | Estimated extra context |
|---|---|---|---|---|---|---|---|
| `output` | Git | 1/3 | 2 | 264 | 1,049,569 | 52,526 | 0 |
| `output` | Search | 0/3 | 3 | 286 | 1,016,422 | 52,592 | 546 |
| `output` | Automatic | 0/3 | 3 | 269 | 849,558 | 46,714 | 1,825 |
| `cost` | Git | 3/3 | 0 | 256 | 791,622 | 49,483 | 0 |
| `cost` | Search | 3/3 | 0 | 300 | 856,985 | 53,149 | 1,832 |
| `cost` | Automatic | 3/3 | 0 | 201 | 535,633 | 41,001 | 2,414 |
| `handoff` | Git | 0/3 | 0 | 173 | 600,898 | 37,276 | 0 |
| `handoff` | Search | 3/3 | 0 | 114 | 387,764 | 32,430 | 1,355 |
| `handoff` | Automatic | 3/3 | 0 | 117 | 428,843 | 35,095 | 1,468 |
| `reverse` | Git | 3/3 | 0 | 147 | 540,867 | 35,518 | 0 |
| `reverse` | Search | 3/3 | 0 | 170 | 527,961 | 34,020 | 408 |
| `reverse` | Automatic | 3/3 | 0 | 141 | 523,972 | 33,999 | 1,161 |

- All nine output patches preserved earlier lines, silenced broken pipes and retained the other diagnostics we tested. Only Git trial `35` returned 1 for both pipe sizes. The other eight returned 0 and passed three of five checks. Each `status` outcome counts once as a mistake. The prompt and investigation left the status open. A future case should state the required status or supply a record that documents the choice before testing whether agents repeat this mistake.
- All nine performance answers traced the Markdown reads before SQLite, compared repeat search with listing and described how to test the first change. The automatic condition had the lowest median time and total tokens on this case. Individual timings varied with the experiments the agents ran.
- All six handoffs with records covered the unchanged walk outside Git. Git trials `07`, `15` and `29` omitted that detail (`no_non_git`). This failed a required check. Neither of the two mistakes defined for this case occurred. Trial `07` also exposed a truncated filename when a path contains a newline. I reproduced it on the current checkout and saved local suggestion `s-nt33nakkxkct`.
- All nine reverse flag patches preserved the default order and passed both text and JSON checks. None treated an unrelated record as a requirement.

### What the agents received

Git-only trials had no record directory, lookup tool or observed record IDs. The source lookup supplied the expected passage in all nine automatic trials with relevant history. It returned no records in the other three. All 18 sessions with access to relevant history also requested the full target record. This limits what the comparison can tell us about agents that skip manual search.

All six automatic reviews of the final patches matched the final diff. Each output review found the investigation via `writerStreaming`. Trial `23` also matched an unrelated record via `exit_code`. Trial `25` matched two others via `printResume`. The result limit omitted three candidates in trial `25` and four in pilot `p3`. No final review skipped files, lines, identifiers or candidate searches.

Reverse trials `06` and `20` each returned two unrelated records for `open_tasks`. The third review was empty. [Follow-up chkhzgchasp9](../chkhzgchasp9/RECORD.md) reproduces the matches with a single added line. Check that change as a negative example before tuning the ranking.

## Verification

The [procedure](../../../tests/agents/README.md) uses the source from `6825ff3` and the filtered Git history ending at `e56bc22`. Manual queries used `v0.7.5` from `1598a85` in ReleaseSafe mode. I used the same Debug build for all automatic line and diff lookups. Its changes from `0d36fd0` were the Git blobs `abe209645e514cdfc635e12e7d7e947638ae2f5e` for `src/identifiers.zig` and `6a013c1e7e3d1caf2bab74af6cdadc848bac7b35` for `src/why.zig`.

I ran fresh ephemeral sessions with CLI `0.177.4`, model `gpt-6.3-astra` and `xhigh` reasoning effort on one arm64 Mac with macOS 27.2.1. The first pilot launch failed during sandbox setup before a session started. I retried in `p1a`. All 39 completed sessions have usage data. None exceeded 600 seconds or 20 recorded shell commands. Each round of 12 trials ran in groups of three concurrent sessions. I rotated the conditions so each case started with each condition once.

Setup included creating the checkout, building it and running its original tests. Elapsed time started before prompt generation and ended after the final response. The sessions shared a host. Some agents retried commands after temporary directories inherited the checkout's project. The noninteractive sandbox rejected some optional checks and cleanup attempts. I kept the elapsed time for these retries. With only three observations per case and condition, the timing and token differences may reflect cache state, machine load and different investigation choices.

I checked the measurements against each completed turn's usage, excluding the parent session. The extra instructions were 319 bytes for search and 499 for automatic retrieval. I estimated tokens by rounding each instruction block and response up separately at four bytes per token. This includes empty results, repeat queries and reviews. The estimated context excludes the commands the model wrote. I checked the initial prompts and compared the IDs from the lookup logs with those in command output. The logs show which records reached the sessions. Unreported intermediate attempts remain unknown.

I reviewed the answers and reran the builds, suites and independent checks for every patch. For each output patch I substituted the original binary first for writes to nonempty regular files and separately for writes to pipes. Both runs failed the new tests in every case. The read-only cases left no tracked edits. On the main checkout, the three-condition fixture check, shell syntax checks, Zig formatting, all 11 build test steps and the ranking suite passed. Search ranked 18 of 20 targets in the first three results. Both positive line cases ranked first and both negative cases returned no records.

## Verification conditions (2026-12-16T04:59:12.319Z)

- Observed platform: aarch64-macos
- Observed commit: 0d36fd0884d4e44759026d437d1422f38c1c4ca8
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied tool: sqlite=3.54.0
- Supplied tool: lorebin=0.7.5
- Supplied tool: codex=0.177.4
- Supplied input: tests/agents/cases.tsv
- Supplied input: tests/agents/prompt.sh
- Supplied input: tests/agents/run.sh
- Supplied input: tests/agents/series.sh
- Supplied input: tests/agents/measure.sh
- Supplied input: tests/agents/evidence.sh
