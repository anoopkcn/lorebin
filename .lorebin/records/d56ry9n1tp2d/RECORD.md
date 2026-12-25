# Keep verification under show and use one suggestion command group

- TYPE: rule
- CREATED: 2026-12-16T02:08:22.949Z
- UPDATED: 2026-12-16T02:15:13.030Z
- SOURCE: 21sxdh72g88y, r52xeppwtnv4, k6xk2cqqz6bz, gsjew4a92bjr
- ACTION: {"id":"d56ry9n1tp2d","action":"create","statement":"ed50554c360cb0f8977c04cb23e034140581c75f69e4e7a98ed23d6da4ac7d5e","created":{"at":"2026-12-16T02:08:22.949Z"},"data":{}}

## Decision

Keep verification under `show ID --evidence` and `show --stale`. Use `suggestion` as the only group name for suggestion operations, without a shorthand alias. Use `suggestion list` for the inbox and outbox together. Do not add `--inbox`, `--outbox` or separate inbox and outbox actions to `suggestion`. Keep `show ID` as the common way to read an item.

## Why

People and agents should have fewer commands to learn. Count both top-level commands and nested actions when evaluating a change. Keep common lookups short and show only the options that apply to the selected operation.
