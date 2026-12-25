# Report stale next steps and unapproved supersession in doctor

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:36:04.415Z
- TAGS: agents, workflow
- FILES: src/Catalog.zig, src/Record.zig, src/main.zig, src/help.zig, tests/cli.sh, README.md
- VERIFIED: 2026-12-13
- BASED-ON: 33fb25fe1fb9
- UPDATED: 2026-12-22T00:46:02.581Z
- ACTION: {"id":"ngespj1ghmx4","action":"create","statement":"e2367ff83af243b398791109fbef69961bd9deb3ff02d7a144f165a4ca9b1dd5","created":{"at":"2026-12-12T18:36:04.415Z"},"data":{}}
- ACTION: {"id":"6c6d2yz0bs4a","action":"edit","statement":"960f18d3ebe5587e0e8d91a456c472af55345eed28d28f9a52c5be11866a1492","created":{"at":"2026-12-22T00:46:02.581Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-ngespj1ghmx4","action":"close","statement":"960f18d3ebe5587e0e8d91a456c472af55345eed28d28f9a52c5be11866a1492","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Make `lorebin doctor` report record mistakes that the skill currently asks agents to avoid from memory. A check in the CLI catches them every time, while a rule in the skill depends on each agent remembering it. The idea comes from Lauren Tan's interview on agent-merged pull requests ([video](https://www.youtube.com/watch?v=JpZvKcq_OPQ)): watch where agents go wrong and turn each repeated mistake into a lint rule.

## Findings

Ten closed tasks still showed a next step in `resume`. Some instructions described work the same record said was complete. Others contained findings worth keeping under their own headings.

The [earlier investigation](../33fb25fe1fb9/RECORD.md) showed that a proposal with `SUPERSEDES` could outrank the decision it cited. Proposals should cite that decision with `SOURCE` until a maintainer approves the replacement.

## Acceptance criteria

- `doctor` reports each new problem with the record path, the line of the property or heading, and a reason, in text and in `--json`.
- Existing link, dependency and cycle checks report the same problems as before.
- Records that follow the design produce no new reports. Run `doctor` on this repository's records to confirm.

## Resolution

`doctor` uses the same heading and section rules as `resume` to report nonempty next steps on closed tasks. The heading line identifies the problem and the JSON `target` is `null`. The checks stay in `doctor` so `close` still changes only the status. Short tasks can omit `Next step` and verification dates.

`doctor` reports the `SUPERSEDES` line and target when a task claims to replace another record, the record types differ or the replacement carries a [known unapproved status](../../../README.md#doctor). Custom labels remain available because notes and decisions have no required approval state. Search ranking is unchanged. All findings use exit code `2` so scripts can keep a single check.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites and `sh tests/smoke.sh zig-out/bin/lorebin` passed. The CLI fixtures check text and JSON diagnostics, valid replacements, fenced examples, empty sections and existing link errors. I also checked a dated heading with nested instructions and CRLF line endings, all ten documented status labels and a cycle that included an unapproved replacement.

After retiring the ten obsolete handoffs, `resume` returned no next step for any of those tasks and `doctor --json` returned an empty problem list for the repository.
