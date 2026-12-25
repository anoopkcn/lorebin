# 0.11 - Verify CLI consistency before v0.12 testing

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T02:08:23.080Z
- UPDATED: 2026-12-16T02:55:07.326Z
- SLUG: cli-consistency
- TAGS: roadmap, v0.11
- FILES: README.md, website/docs/index.html, src/help.zig, skills/lorebin/SKILL.md, tests/cli.sh, tests/skill.sh, tests/smoke.sh
- REQUIRES: cfg49f6d71kr
- SOURCE: d56ry9n1tp2d, 21sxdh72g88y, tbk0v4q5hy50
- FILES: website/index.html
- FILES: skills/lorebin/references/connections.md
- FILES: skills/lorebin/references/suggestions.md
- VERIFIED: 2026-12-16
- ACTION: {"id":"qrb0hy9qacp7","action":"create","statement":"06c73cfed1465fa530ddc8b9b3eb70cc4cf622d652c90efe3ff98290df49ffe6","created":{"at":"2026-12-16T02:08:23.080Z"},"data":{}}
- ACTION: {"id":"import-qrb0hy9qacp7","action":"close","statement":"06c73cfed1465fa530ddc8b9b3eb70cc4cf622d652c90efe3ff98290df49ffe6","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Check that developers, agents and scripts can use the revised CLI reliably before the broader v0.12 evaluation.

## Acceptance criteria

- Compare the v0.10 and v0.11 command lists, counting nested actions and aliases. Show which commands users can stop learning. Document the new commands and check exit codes and JSON results. Remove obsolete command forms without compatibility aliases.
- Run the documented workflows in temporary projects. Check that CLI help, the README, website and agent guidance agree. Preserve the short path from `search --brief` to `show ID --brief`.
- Run `zig build test` and the smoke test. Compare output size, help calls and incorrect invocations for the same lookups. Report any regressions or untested cases for v0.12.

## Resolution

The top-level menu has 19 commands, down from 22. Project and skill still have 15 actions combined. The 11 suggestion actions bring the nested total to 26. The menu keeps `ls` for `list` and `--version` for `version`. The maintainer chose a clean break for changed command forms. Public help and guides describe the new syntax only.

## Verification

On macOS, `zig build test`, `sh tests/smoke.sh zig-out/bin/lorebin` and `git diff --check` passed.

The same `search --brief` and `show --brief` lookup used two invocations, zero help calls, zero errors and 161 output bytes on each build. The main help fell from 1,971 to 1,502 bytes. Sample JSON matched for normal and brief search and show, both verification views, related work, suggestion history and a single-direction list. Invalid combinations exit 2. All 41 command reference entries resolved and the README example worked in a temporary project. Fresh agent sessions and execution on Linux and Windows remain for v0.12.

## Verification conditions (2026-12-16T02:54:42.328Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1
