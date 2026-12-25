# Keep proposal status separate from the type of work or knowledge proposed

- TYPE: rule
- CREATED: 2026-12-20T04:06:07.196Z
- UPDATED: 2026-12-24T03:19:42.086Z
- FILES: src/Suggestion.zig, tests/coordination.sh
- SOURCE: 0fht20a6nxm8, veb50bvwr86k
- SUBJECT: suggestions.state
- DATA: {"policy":"Keep the proposed content type and derive inbox or outbox from the receiving and sending projects."}
- EXTENDS: vgs5gyq5bxs3+supersedes
- ACTION: {"id":"tvd9mm3y3waj","action":"create","statement":"2cc72eeebe915952d4dac0f9ddd6919d9c5bfd063ad7dd9b71fb4fd5e7b5b93a","created":{"at":"2026-12-20T04:06:07.196Z"},"data":{}}
- ACTION: {"id":"c295g1txr5r1","action":"edit","statement":"b4968faa173526ddf3b206ece82c3de85c904a2a7ecfa6981bc10c4d5c71ec63","created":{"at":"2026-12-24T03:19:42.086Z","actor":"akc"},"data":{}}

Use `add TITLE --propose` for approval before work can start or knowledge takes effect. Use `--type` to specify the proposed knowledge and `--to PROJECT` to send a proposal to another project. Review of a task's finished result is a separate choice made with `--review`.

Use `list --proposals` for incoming proposals, `list --proposals --sent` for sent proposals and `list --proposals --both` for both directions. Add `--all` for archived items. A local proposal belongs only in the inbox. Use `show ID --full` to inspect the item and `show ID --history` for its review history.

A private assessment uses `review ID --message TEXT`. Send a request for changes with `review ID --request --message TEXT` and reply with `review ID --reply --message TEXT`. Decline an incoming proposal with `dismiss ID` or retract your own with `dismiss ID --withdraw`. Preview a batch of automatic acceptances with `accept --automatic --dry-run`.

## Rationale

Reviewers need the proposed type, evidence and conditions before deciding. A pending decision cannot affect resolution. Acceptance of new work creates a task in the inbox. Acceptance of new knowledge creates a record. The original proposal ID keeps the review history and links to the accepted item.
