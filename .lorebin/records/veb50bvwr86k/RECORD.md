# Keep ongoing activity in the inbox and project knowledge and completed work in records

- TYPE: rule
- CREATED: 2026-12-20T04:05:56.971Z
- UPDATED: 2026-12-24T03:19:41.976Z
- FILES: src/commands.zig, src/main.zig, src/help.zig, tests/lifecycle.sh
- EXTENDS: 8134qvebzdgr+supersedes
- ACTION: {"id":"veb50bvwr86k","action":"create","statement":"691d21773b46f7d476097f082afb00428c0e2a39daf2f45d354abc26d328f11c","created":{"at":"2026-12-20T04:05:56.971Z"},"data":{}}
- ACTION: {"id":"zct1svhgbmpe","action":"edit","statement":"49a27dd7b6edd3758f10c052184ee003134486d6d555eb08395dcd86a7eb0995","created":{"at":"2026-12-24T03:19:41.936Z","actor":"akc"},"data":{}}
- EXTENDS: d56ry9n1tp2d+supersedes
- ACTION: {"id":"k8nnphs5bx6g","action":"edit","statement":"f026220e03f6ab689c99a5087511bc30e1f154bb96838495e7a4a271c0a652cd","created":{"at":"2026-12-24T03:19:41.976Z","actor":"akc"},"data":{}}

## Decision

Use `lorebin list` for the inbox. It shows open tasks and pending incoming proposals. Use `list --ready` for available work, `list --mine` for current claims and `list --needs-me` for decisions. Use `list --records` for project knowledge and completed work. The combined view, `list --all`, also includes archived proposals and private drafts.

Keep one command per action. Select related operations with flags. Avoid subcommands and aliases. Use `show ID` to read an item, `show ID --history` for revisions and attempts, `show ID --references` for mentions and `show ID --explain` for evidence. Use `verify ID` to inspect checks and `verify --stale` to find results that need another check. Keep `--help` and `--version` as flags. Use `--help --all` for the full reference.

## Work and review

`add TITLE` starts a task. Claim it with `claim TASK`. Use the claim ID for `report`, `finish`, `claim CLAIM --renew` and `claim CLAIM --release`. A successful `finish` closes the task by default. Choose `--review human`, `--review independent` or `--review both` at creation to require approval, a different worker's review or both in that order. A passing check can be required separately with `--require-check`.

Keep the same task in the inbox throughout review. Use `accept TASK` to approve a submitted result or `review TASK --request --message TEXT` to return it for changes. A failed independent check followed by release also returns it for changes. Completion puts the task in records. `reopen TASK` returns it to the inbox with its history intact.

## Rationale

Saving knowledge should leave current work easy to find. Keeping one task ID through review preserves its history and keeps dependent tasks blocked until the work is complete. A short menu and consistent flags give people and agents fewer commands to learn.
