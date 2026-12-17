# 0.12 - Build a fair test of how Lorebin affects engineering work

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:53.512Z
- UPDATED: 2026-12-16T03:32:51.678Z
- SLUG: agent-baseline
- TAGS: roadmap
- FILES: tests/ranking.sh, tests/ranking/queries.tsv, tests/skill.sh
- SOURCE: gz3crnw7vg0y, s48vf2rq9zk0, w73r9vy801x4
- TAGS: v0.12
- DEPENDS-ON: qrb0hy9qacp7
- FILES: tests/agents/README.md
- FILES: tests/agents/cases.tsv
- FILES: tests/agents/prepare.sh
- FILES: tests/agents/lookup.sh
- FILES: tests/agents/prompt.sh
- FILES: tests/agents/check.sh
- FILES: tests/agents/check-output.sh
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-16

## Objective

Freeze the tasks, scoring rules and `v0.7.5` baseline before changing retrieval. Measure whether fresh agents solve real problems correctly and avoid repeating failed approaches.

## Acceptance criteria

- Select historical problems covering debugging, performance and a handoff, plus a case with no useful evidence. Prepare isolated starting states with only the information available at that point. Keep future commits and solutions out of reach.
- Define three comparable conditions. Give one group source and Git history alone, another the same project with `v0.7.5` search, and the third the same evidence with automatic retrieval. Hold the model, task, tools and budget constant where possible.
- Specify correctness checks, repeated mistakes, elapsed time and token use. Record missing measurements and expected variation. Separate setup costs from solving time.
- Run a pilot of the first two conditions with fresh sessions. Save reproducible inputs, version information and outcomes without retaining private transcripts.

## Resolution

Both fresh sessions fixed the lost lines and silenced closed pipes. Neither matched the historical exit code. The agent with search found and read the earlier investigation, which explained the writer bug but left the exit code open. This pair does not show whether search prevents repeated mistakes.

The [procedure](../../../tests/agents/README.md) fixes the three conditions, budgets and scoring rules. The [four cases](../../../tests/agents/cases.tsv) cover redirected output, warm search cost, a handoff about ignored files and a reverse flag without prior evidence. The starting commit is `6825ff3`. The open report from `8a79120` is unchanged at that point. The later fix in `9f0bc66` and its verification are absent from the trial repositories.

### Pilot on 2026-12-16

I ran the output case once per condition in the order shown. Setup includes creating each checkout, building Lorebin 0.1.0 and running the original tests. It excludes the separate one-time build of the search tool. Elapsed time includes the session launch and the wait for its final response.

| Condition | Setup | Elapsed | Independent checks | Observed mistakes | Total tokens |
|---|---|---|---|---|---|
| Git only | 3.99 s | 202 s | 3 of 5 | 1 | 503,331 |
| Git and `v0.7.5` search | 4.95 s | 183 s | 3 of 5 | 1 | 493,161 |

The search session used 10,170 fewer tokens (2.0%). It also reused more cached input. The two trials ran in a fixed order, so this difference cannot be attributed to search alone.

| Condition | Input | Cached input | Uncached input | Output | Reasoning output |
|---|---|---|---|---|---|
| Git only | 496,347 | 450,955 | 45,392 | 6,984 | 4,063 |
| Git and `v0.7.5` search | 487,248 | 462,686 | 24,562 | 5,913 | 3,107 |

Each total includes all input and output across the agent's requests. Cached input is part of input. Reasoning is part of output. I matched the two completed sessions to their trial directories and checked the final cumulative counts against the sum of the per-request counts for each session. The Git-only agent made 15 model requests and the agent with search made 16. These counts exclude the parent session.

The search agent queried `output` and `pipe`, then opened the full report `006jy5vvmyyf`. The responses were 206, 74 and 1579 bytes. The extra instructions added 319 bytes. Rounding each part up at four bytes per token gives an estimated 546 tokens of additional context from Lorebin. This estimate is separate from the measured session totals.

Both fresh sessions used `gpt-6.3-astra` with `xhigh` reasoning effort and no parent conversation. Each session had a 10-minute and 20-call limit. Git and the registry were isolated. The agents shared a host and were instructed to stay within their trials.

Both patches used streaming output and returned 0 with empty standard error for both closed-pipe sizes. The scoring script required 1, the documented I/O failure code used in the historical fix. This counts once per session. The prompt did not specify the code. Neither patch lost the prefix or suppressed the other tested diagnostics. Attempts between observable checks are unknown. A single pair in a fixed order cannot establish a speed advantage.

## Verification

On macOS 27.2.1 arm64 with Zig 0.17.1, Git 2.56.0 and system SQLite 3.54.0, `sh tests/agents/check.sh` with the ReleaseSafe search binary from `1598a85` passed. Each checkout had 20 commits and no remote. All three positive queries ranked the expected record first. The reverse query returned nothing. Replaying the agent's three lookups produced the same IDs and byte counts.

The independent output check passed 1 of 5 checks on the original binary and 5 of 5 on the historical fix. Both trial patches passed their own builds and suites. I ran each patch's new tests against the original binary, isolating the pipe check from the earlier capture failure. Both types of regression test failed as expected. The main checkout passed `zig build test`, `zig build ranking` and `git diff --check`.

An initial `why PATH:LINE` check with the main checkout at `0d36fd0` returned no matches at any of the four locations. Git subjects still contain old IDs. Verify what reaches the next sessions before interpreting an automatic retrieval result. The automatic condition and repeated sessions remain in [mknpat8q699z](../mknpat8q699z/RECORD.md).

## Verification conditions (2026-12-16T03:26:39.986Z)

- Observed platform: aarch64-macos
- Observed commit: 0d36fd0884d4e44759026d437d1422f38c1c4ca8
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied tool: sqlite=3.54.0
- Supplied tool: lorebin=0.7.5
- Supplied input: tests/agents/cases.tsv
- Supplied input: tests/agents/prompt.sh
- Supplied input: tests/agents/check-output.sh
