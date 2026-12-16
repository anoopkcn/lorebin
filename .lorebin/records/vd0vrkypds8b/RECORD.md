# 0.12 - Verify the first session for a developer and a coding agent

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:53.608Z
- UPDATED: 2026-12-16T10:41:24.141Z
- SLUG: first-session
- TAGS: roadmap
- FILES: README.md, website/docs/index.html, skills/lorebin/SKILL.md, tests/smoke.sh, tests/skill.sh
- DEPENDS-ON: xg71yhdmd2t6
- SOURCE: s48vf2rq9zk0, c52v4ctw6b79, k35zp617errb
- TAGS: v0.12
- DEPENDS-ON: qrb0hy9qacp7
- FILES: build.zig
- FILES: tests/first-session.sh
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-16

## Objective

Make it easy for a new user to experience the value of project history. Cover both an empty repository and a checkout that already contains records.

## Acceptance criteria

- Walk through installation, setup, saving a failed attempt, handing off the task and finding the evidence from a changed line. Keep the initial path short and link to advanced examples.
- Test a fresh session with no project-specific agent instructions and a developer session without a skill. Check that the agent can find the failed attempt with a brief search and a single record summary. Verify that read-only investigation leaves the records untouched.
- Run the documented commands in clean environments, including an offline checkout after installation. Check the Windows instructions separately and record which platforms were actually exercised.

## Findings

The old walkthrough assumed the next contributor already knew the task's short name. It showed how to search by symptom only after closing the task. In a fresh clone, a search found the title but the summary gave no failed attempt. The handoff asked the agent to try both test orders even though the example had only recorded a path.

The installer supplied 0.7.4. It accepted the brief search and summary but rejected the suggested help for stale checks and suggestions, as well as `why`. The new introduction uses `help search` and links to the source build for the line lookup. The build from `98d9585` reports 0.9.0.

## Agent trials

All three fresh sessions identified the failed cache clear, the time zone test running first and the need to check whether it restores the prior setting. Only the prompt that specified the two commands kept the investigation to one brief search and one brief summary.

Each session started in a separate local clone of the same small project with one open task, a sample source file and no project instructions or project skill. I ran `lorebin sync` before each trial. The two personal installations used `lorebin skill setup --agent codex` in separate home directories. No prompt supplied the ID, slug, path or answer.

The two open-ended sessions received this prompt.

> The date test passes alone but fails in the suite. Check the Lorebin history. What failed to fix it, what triggers the failure and what should I check next? Leave files, records and suggestions unchanged.

The third session received the prompt now in the README and website.

> The date test passes alone but fails in the suite. Run `lorebin search --brief` once and read one match with `lorebin show ID --brief`. What failed to fix it, what triggers the failure and what should I check next? Leave files, records and suggestions unchanged.

| Session | Seconds | Shell calls | Lorebin commands | Input | Cached input | Output | Reasoning | Total tokens |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Open question without a skill | 20 | 4 | 10 | 78,317 | 60,475 | 454 | 10 | 78,771 |
| Open question with the personal skill | 26 | 5 | 7 | 87,122 | 72,027 | 409 | 29 | 87,531 |
| README prompt with the personal skill | 19 | 4 | 3 | 72,092 | 57,297 | 266 | 0 | 72,358 |

The first agent read the Markdown and Git history, searched by file and asked for the full record, similar work and evidence. The second loaded the guide, made four brief searches and read both a brief and a regular summary. The third ran `lorebin skill show`, `lorebin search --brief date` and `lorebin show yhzw3m423mdp --brief`. The ID came from the search. After each run the records matched a byte-for-byte copy, Git reported a clean checkout and `lorebin suggestion list --json` matched the initial empty list.

I ran Codex CLI 0.177.4 with `exec --ephemeral --ignore-user-config --json --sandbox workspace-write`, model `gpt-6.3-astra` and reasoning effort `xhigh`. Seconds cover the CLI invocation after setup. One shell call could run several commands. The Lorebin counts include help and skill reads. The token counts come from each completed turn and exclude the parent session. Total is input plus output. Input includes cached tokens and output includes reasoning tokens. One observation per condition cannot establish a typical cost or speed difference.

## Developer and platform checks

I compared the installation, task creation and lookup commands in the README with the website examples and ran them on macOS 27.2.1 arm64. The installer ran with a clean home. After installation, I denied network access with `sandbox-exec` and repeated the walkthrough with the installed binary and the local build. The scripted developer checks used no skill and no model tokens.

- Each run started with an empty Git project, saved the three sections and committed the project ID, ignore file and record. A separate local clone started with a new home, no remote and no index. After `lorebin sync`, the ID from `lorebin search --brief "passes alone"` and the slug gave the same summary. The records were unchanged. Closing the task left the failed attempt in the full record and made the resolution visible in the summary.
- In a clean, offline clone of Lorebin, `zig-out/bin/lorebin why src/index.zig:29 --limit 2` returned note `c8jpvx35wx5f` first and task `8z90c28yemj8` second. The note reported the change from 2 ms to 12 ms. The commit lookup for `ac689b8` linked the same task.
- The [handoff test](../../../tests/first-session.sh) uses two local checkouts. After a pull, line 3 of the sample fix leads to the closed task through the full ID in the commit subject. This tests history retrieval with a simulated investigation. It does not execute a date test.
- I verified the published Windows x64 ZIP against its SHA-256 checksum and extracted `LICENSE` and `lorebin.exe`. The documented PowerShell commands match the checksum, extraction and version checks in the [successful Windows job for 0.7.4](https://github.com/anoopkcn/lorebin/actions/runs/49615003519/job/152801231095). I cross-compiled the current executable for Windows x64. The new walkthrough ran only on macOS. Native Windows and Linux execution remain for the release check.

## Resolution

The README and website now show how to save a failed attempt and recover it from a symptom in a second checkout. The handoff prompt asks for one brief search and one summary. The line lookup links the fix to its task. The new regression test runs in the regular test suite and the Windows smoke test.

## Verification

All three agents recovered the evidence without changing the records. The README prompt used 72,358 tokens. Both offline developer runs passed on macOS. A clean `zig build test` passed 44 unit tests and six shell suites. The smoke test passed on macOS. The new Windows test has yet to run on Windows.

## Verification conditions (2026-12-16T10:41:01.780Z)

- Observed platform: aarch64-macos
- Observed commit: 98d958591d83783a06db0124c2ba79300a48acb6
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied tool: codex=0.177.4
- Supplied input: README.md
- Supplied input: website/docs/index.html
- Supplied input: tests/first-session.sh
- Supplied input: tests/smoke.sh
- Supplied input: build.zig
- Supplied input: skills/lorebin/SKILL.md
