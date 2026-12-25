# Keep suggestion state independent of record type

- TYPE: rule
- CREATED: 2026-12-17T14:50:06.400Z
- UPDATED: 2026-12-17T14:50:06.400Z
- FILES: src/model.zig, src/Suggestion.zig, src/main.zig, tests/cli.sh
- SOURCE: 0fht20a6nxm8, d56ry9n1tp2d
- SUBJECT: suggestions.state
- DATA: {"policy":"Keep the proposed content type and derive inbox or outbox from the receiving and sending projects."}
- ACTION: {"id":"vgs5gyq5bxs3","action":"create","statement":"f61dc1569ecfbf7ad411c937ef6e383e7df5bb41e062fd3649fbf0fef45d6627","created":{"at":"2026-12-17T14:50:06.400Z"},"data":{}}

Use `list --inbox` or `list --outbox` with `--type` to browse active proposals. Keep `suggestion list` for the combined view. Creating a record on acceptance preserves the suggestion ID in `SUGGESTION` and links the original review to the reserved record ID.

## Rationale

A proposed decision needs its value and conditions during review. It can affect resolution only after acceptance. One registry entry lets both projects follow the same review while keeping private notes local. A local proposal belongs only in the inbox.
