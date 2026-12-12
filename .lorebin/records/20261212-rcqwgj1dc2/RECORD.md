# Phase 4 - Enable directional connections and control search scope

- TYPE: task
- STATUS: OPEN
- DEPENDS-ON: 20261212-rcqvjgppke
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Let users control which projects contribute evidence automatically and choose a different search scope for one command.

## Acceptance criteria

- Git can carry suggested connections. Only connections explicitly enabled by the local user grant access. Connections are directional and follow one hop by default. Explicit transitive searches respect a depth limit.
- The [unified search command](../20261212-w78zj7y8hy/RECORD.md) supports `--local`, `--project` and `--global` as of [Phase 3](../20261212-rcqvjgppke/RECORD.md). Add `--connected` and settle how automatic retrieval should work now that the separate `context` command is gone.
- `ls`, `ready` and `resume` stay local. Each lookup stays inside its selected project root.

## Search scopes

The fixture has three registered projects. Each has one matching record. A connects to B and B connects to C. Each matching project should appear once.

| Checkout | Search options | Expected projects |
|---|---|---|
| A | No options | A |
| A | `--local` | A |
| A | `--connected` | A, B |
| A | `--connected --depth 2` | A, B, C |
| A | `--project C` | C |
| A | `--global` | A, B, C |
| B | `--connected` | B, C |
| C | `--connected` | C |
| Fresh clone of A | `--connected` | A |

## Verification

Run `zig build test`. In isolated projects A, B and C, suggest a connection from A to B, then enable it locally and connect B to C. Check each scope, the reverse direction, depth limits and a cycle. Verify that cloning A alone does not activate the connection.

## Next step

Let users opt into direct connections for ordinary searches in a checkout. Verify that explicit scopes override the setting and that other record commands stay local.
