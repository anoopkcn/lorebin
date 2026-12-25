# 0.11 - Consolidate suggestion operations under one command

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T02:08:23.049Z
- UPDATED: 2026-12-22T00:46:02.536Z
- SLUG: cli-suggestion
- TAGS: roadmap, v0.11
- FILES: src/main.zig, src/help.zig, src/Suggestion.zig, tests/cli.sh, skills/lorebin/references/suggestions.md
- REQUIRES: eg5tapk01wtb
- SOURCE: d56ry9n1tp2d, gsjew4a92bjr, 0fht20a6nxm8
- FILES: src/index.zig
- VERIFIED: 2026-12-16
- IMPLEMENTS: d56ry9n1tp2d
- ACTION: {"id":"cfg49f6d71kr","action":"create","statement":"75381b1cf364ed9777b2fe8f564cd2630c215fd8cbfc9196d119d17d1f536d53","created":{"at":"2026-12-16T02:08:23.049Z"},"data":{}}
- ACTION: {"id":"v63gw3t470fz","action":"edit","statement":"6c7d7512b3fab9fc82ae1083c1dd6e074a42e2f0ce753cbf14d0e9f49c42e0ff","created":{"at":"2026-12-22T00:46:02.536Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-cfg49f6d71kr","action":"close","statement":"6c7d7512b3fab9fc82ae1083c1dd6e074a42e2f0ce753cbf14d0e9f49c42e0ff","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Use one `suggestion` group. Reduce the number of commands people and agents need to learn while making it clear when a message will leave the project.

## Acceptance criteria

- Map the existing submission, queue, review, history and acceptance workflows to the smallest set of actions that covers them. Count nested actions as well as top-level commands. Avoid a shorthand alias and keep `show ID` for reading an item.
- Use `lorebin suggestion list` for both the inbox and outbox. Show local suggestions once. Label incoming items with `From` and sent items with `To`. Reject `--inbox` and `--outbox` throughout the `suggestion` group. Do not add separate inbox or outbox actions.
- Preserve the current defaults by listing pending and accepting inbox items alongside all sent items, newest first. Apply filters, `--reverse` and `--limit` to the combined results. Let `--all` include completed inbox items and `--status` select a state across both directions. Check that text and JSON list the same IDs in the same order.
- Distinguish local labels and private reviews from requests and replies visible to another project. Test both directions in disposable connected projects. An invalid invocation must never send a message or change a record.
- Preserve acceptance policies, source links, preview revisions, reserved IDs and retry behavior. Remove the old command forms. A record edit must never send a suggestion reply.

## Resolution

`suggestion list` combines active inbox items with all sent items, newest first. Local items appear once. `suggestion new` and `suggestion send` make the destination explicit. `suggestion edit` changes local labels. `suggestion review` records a private note. `suggestion request` asks the sender for changes and `suggestion reply` sends a follow-up to the recipient. `suggestion history` reads the exchange. Acceptance, dismissal and withdrawal are actions in the same group. The superseded entry points were removed at the maintainer's request.

## Verification

Disposable connected projects covered mixed queues, direction labels, local metadata, filters, limits and privacy. Incorrect directions and obsolete invocations did not add events. The combined list matched the union of both queues created with the prior build. A preview and acceptance added a sender reply to the target record. History, policy, conflicting preview, reservation and retry tests passed.

## Verification conditions (2026-12-16T02:54:42.213Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1
