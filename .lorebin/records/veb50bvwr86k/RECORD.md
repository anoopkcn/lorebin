# Keep ongoing activity in the inbox and project knowledge and completed work in records

- TYPE: decision
- CREATED: 2026-12-20T04:05:56.971Z
- UPDATED: 2026-12-20T04:05:56.971Z
- FILES: src/commands.zig, src/main.zig, src/help.zig, tests/lifecycle.sh
- SUPERSEDES: 8134qvebzdgr, d56ry9n1tp2d

## Decision

Use `lorebin list` for the inbox. It shows open tasks and pending incoming proposals. Use `list --ready` for available work, `list --mine` for current claims and `list --needs-me` for decisions. Use `list --records` for project knowledge and completed work. The combined view, `list --all`, also includes archived proposals and private drafts.

Keep one command per action. Select related operations with flags. Avoid subcommands and aliases. Use `show ID` to read an item, `show ID --history` for revisions and attempts, `show ID --references` for mentions and `show ID --explain` for evidence. Use `verify ID` to inspect checks and `verify --stale` to find results that need another check. Keep `--help` and `--version` as flags. Use `--help --all` for the full reference.

## Work and review

`add TITLE` starts a task. Claim it with `claim TASK`. Use the claim ID for `report`, `finish`, `claim CLAIM --renew` and `claim CLAIM --release`. A successful `finish` closes the task by default. Choose `--review human`, `--review independent` or `--review both` at creation to require approval, a different worker's review or both in that order. A passing check can be required separately with `--require-check`.

Keep the same task in the inbox throughout review. Use `accept TASK` to approve a submitted result or `review TASK --request --message TEXT` to return it for changes. A failed independent check followed by release also returns it for changes. Completion puts the task in records. `reopen TASK` returns it to the inbox with its history intact.

## Rationale

Saving knowledge should leave current work easy to find. Keeping one task ID through review preserves its history and keeps dependent tasks blocked until the work is complete. A short menu and consistent flags give people and agents fewer commands to learn.
