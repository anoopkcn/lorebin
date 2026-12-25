# Use new to submit local and cross-project suggestions for review

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-13T21:30:46.988Z
- FILES: src/main.zig, src/help.zig, src/Suggestion.zig, src/Registry.zig, src/index.zig, tests/cli.sh, skills/lorebin/SKILL.md, README.md, website/docs/index.html, website/index.html
- VERIFIED: 2026-12-13
- SOURCE: gjw8p9vkbqhm, 0fht20a6nxm8, 5xpd9pvgp7gm, sc9tr8825mzq
- ACTION: {"id":"gsjew4a92bjr","action":"create","statement":"03b3a26fa438f7dedb569b6809e586039e9efd478ae063435924654b297d429e","created":{"at":"2026-12-13T21:30:46.988Z"},"data":{}}
- ACTION: {"id":"import-gsjew4a92bjr","action":"close","statement":"03b3a26fa438f7dedb569b6809e586039e9efd478ae063435924654b297d429e","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let agents save a concrete observation for another reviewer when they are unsure whether it deserves a record. Use one creation command for immediate records, local proposals and proposals to connected projects. Keep pending items out of Git and ordinary record searches.

## Implementation plan

1. Replace `suggest TITLE --to PROJECT` with `new TITLE --outbox PROJECT` without an alias. Preserve the enabled direct connection, local source and Markdown body requirements. Keep the existing review commands and duplicate detection for previous submissions.
2. Add `new TITLE --inbox` for local tasks and notes. Accept a title alone or include files, tags, a source and a Markdown body. Support `--stdin` on ordinary `new` too. Reject conflicting destinations and keep decisions out of both queues.
3. Extend the local registry to store optional sources and local metadata. A local proposal has the same sender and recipient. Show it only in the inbox. On acceptance, preserve the suggestion ID and any local source without inventing a cross-project origin. Reuse the checkout policy and retry logic.
4. Teach the skill when to use the inbox and when to skip a finding. Leave a local proposal for the user or a different agent to review. Update the CLI help, README, design and website examples.
5. Exercise upgrades, duplicate submissions, review permissions, recovery, isolation from Git and search, and both forms of acceptance. Run `zig build test` and check the bundled guide.
6. Extend `new --similar` to check the actionable inbox as well as local open tasks. Rank shared files and title matches with the same scoring rules. Keep the existing three task matches and show up to three inbox matches separately so a reviewer can distinguish a suggestion ID from a record ID.

## Resolution

Use `new TITLE --inbox` to leave a local task or note for the user or another agent to review. Acceptance preserves any files, tags and local source. Cross-project proposals now use `new TITLE --outbox PROJECT --source ID --stdin`. The old command was removed. Registry schema 4 preserves previous proposals and allows local suggestions without a source record. The skill guides agents to leave their own suggestions for others because the CLI cannot identify who invoked it.

After a direct task save, `--similar` checks both open tasks and the actionable inbox. The JSON arrays `.result.similar` and `.result.similar_inbox` have independent three-item limits and report failures separately. A proposal can match by title or file even when there are already three matching open tasks.

## Verification

With Zig 0.17.1, the Debug and ReleaseSafe suites each passed all eight steps, including 13 unit tests, the CLI suite and the embedded skill checks. The smoke test, Zig formatting and Git whitespace checks passed. The CLI tests cover local and incoming proposals, acceptance, dismissal, duplicate detection, metadata, project isolation, both similarity lists and failure of either lookup.

In temporary projects I ran both skill examples through acceptance and checked the results with `doctor`. I upgraded a registry from the previous binary and verified that the pending ID and dismissal reason survived. Resending the pending proposal through the new command returned the original ID. The registry tests also cover an upgrade followed by an interrupted acceptance and retry.
