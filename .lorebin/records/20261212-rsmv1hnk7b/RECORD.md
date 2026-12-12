# Report stale next steps and unapproved supersession in doctor

- TYPE: task
- STATUS: OPEN
- TAGS: agents, workflow
- FILES: src/Catalog.zig, src/main.zig

## Objective

Make `lorebin doctor` report record mistakes that the skill currently asks agents to avoid from memory. A check in the CLI catches them every time, while a rule in the skill depends on each agent remembering it. The idea comes from Lauren Tan's interview on agent-merged pull requests ([video](https://www.youtube.com/watch?v=JpZvKcq_OPQ)): watch where agents go wrong and turn each repeated mistake into a lint rule.

## Proposed checks

- A closed task whose `Next step` section still has text. `close` changes only the status, so `resume` keeps showing the old instructions to the next reader. Consider having `close` print a warning as well.
- `SUPERSEDES` on a task, or between records of different types. DESIGN.md allows a note to supersede a note and a decision to supersede a decision.
- `SUPERSEDES` on a record marked `STATUS: PROPOSED` or any other status that signals it is not approved. DESIGN.md ("How proposals become decisions") says such a record already outranks the decision it replaces in `context`, and `doctor` does not flag it. With many agents writing records unattended, this is the check most likely to prevent harm.

## Open questions

- Should `doctor` also report an open task with no `Next step`, or a `Verification` section without a `VERIFIED` date? Both conflict with the design's rule that a short task needs no template, so they may belong in a separate warning level.
- `doctor` exits with code 2 on any problem, and the error is named `BrokenLinks`. Decide whether the new checks share that exit code or use a warning level that scripts can tell apart.

## Acceptance criteria

- `doctor` reports each new problem with the record path, the line of the property or heading, and a reason, in text and in `--json`.
- Existing link, dependency and cycle checks report the same problems as before.
- Records that follow the design produce no new reports. Run `doctor` on this repository's records to confirm.

## Verification

Run `zig build test` with CLI fixtures for each check in `tests/cli.sh`, including a record that triggers none of them.

## Next step

`Catalog.problems` in `src/Catalog.zig` only walks `DEPENDS-ON` and `SUPERSEDES` links, and its `Problem` struct has a `target` field that a section check would not use. Decide how to extend `Problem` and the JSON result before adding the checks.
