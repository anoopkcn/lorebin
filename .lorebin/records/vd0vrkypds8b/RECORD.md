# 0.12 - Verify the first session for a developer and a coding agent

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:53.608Z
- UPDATED: 2026-12-16T10:41:24.141Z
- SLUG: first-session
- TAGS: roadmap
- FILES: README.md, website/docs/index.html, skills/lorebin/SKILL.md, tests/smoke.sh, tests/skill.sh
- REQUIRES: xg71yhdmd2t6
- SOURCE: s48vf2rq9zk0, c52v4ctw6b79, k35zp617errb
- TAGS: v0.12
- REQUIRES: qrb0hy9qacp7
- FILES: build.zig
- FILES: tests/first-session.sh
- FILES: CONTRIBUTING.md
- VERIFIED: 2026-12-16
- ACTION: {"id":"vd0vrkypds8b","action":"create","statement":"95ea227a50245f254421875d6ce8d5de6e6ab8e175e62797a79e60a9bef43694","created":{"at":"2026-12-15T22:04:53.608Z"},"data":{}}
- ACTION: {"id":"import-vd0vrkypds8b","action":"close","statement":"95ea227a50245f254421875d6ce8d5de6e6ab8e175e62797a79e60a9bef43694","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Make it easy for a new user to experience the value of project history. Cover both an empty repository and a checkout that already contains records.

## Acceptance criteria

- Walk through installation, setup, saving a failed attempt, handing off the task and finding the evidence from a changed line. Keep the initial path short and link to advanced examples.
- Test a fresh session with no project-specific agent instructions and a developer session without a skill. Check that the agent can find the failed attempt with a brief search and a single record summary. Verify that read-only investigation leaves the records untouched.
- Run the documented commands in clean environments, including an offline checkout after installation. Check the Windows instructions separately and record which platforms were actually exercised.

## Findings

The old walkthrough assumed the next contributor already knew the task's short name. It showed how to search by symptom only after closing the task. In a fresh clone, a search found the title but the summary gave no failed attempt. The handoff asked the agent to try both test orders even though the example had only recorded a path.

The installer supplied 0.7.4. It accepted the brief search and summary but rejected the suggested help for stale checks and suggestions, as well as `why`. The new introduction uses `help search` and links to the source build for the line lookup. The build from `98d9585` reports 0.9.0.

## Developer and platform checks

I compared the installation, task creation and lookup commands in the README with the website examples and ran them on macOS 27.2.1 arm64. The installer ran with a clean home. After installation, I denied network access with `sandbox-exec` and repeated the walkthrough with the installed binary and the local build. The scripted developer checks used no skill and no model tokens.

- Each run started with an empty Git project, saved the three sections and committed the project ID, ignore file and record. A separate local clone started with a new home, no remote and no index. After `lorebin sync`, the ID from `lorebin search --brief "passes alone"` and the slug gave the same summary. The records were unchanged. Closing the task left the failed attempt in the full record and made the resolution visible in the summary.
- In a clean, offline clone of Lorebin, `zig-out/bin/lorebin why src/index.zig:29 --limit 2` returned note `c8jpvx35wx5f` first and task `8z90c28yemj8` second. The commit lookup for `ac689b8` linked the same task.
- The [handoff test](../../../tests/first-session.sh) uses two local checkouts. After a pull, line 3 of the sample fix leads to the closed task through the full ID in the commit subject. This tests history retrieval with a simulated investigation. It does not execute a date test.
- I verified the published Windows x64 ZIP against its SHA-256 checksum and extracted `LICENSE` and `lorebin.exe`. The documented PowerShell commands match the checksum, extraction and version checks in the [successful Windows job for 0.7.4](https://github.com/anoopkcn/lorebin/actions/runs/49615003519/job/152801231095). I cross-compiled the current executable for Windows x64. The new walkthrough ran only on macOS. Native Windows and Linux execution remain for the release check.

## Resolution

The README and website now show how to save a failed attempt and recover it from a symptom in a second checkout. The handoff prompt asks for one brief search and one summary. The line lookup links the fix to its task. The new regression test runs in the regular test suite and the Windows smoke test.

## Verification

Both offline developer runs passed on macOS. A clean `zig build test` passed 44 unit tests and six shell suites. The smoke test passed on macOS. The new Windows test has yet to run on Windows.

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
