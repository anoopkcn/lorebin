# Phase 4 - Enable directional connections and control search scope

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.467Z
- REQUIRES: 68fpr0d77qv2
- SOURCE: xaxm33vpq51m, e2z4c29cg2bb, wd7009ta144k
- FILES: src/Project.zig, src/Registry.zig, src/main.zig, src/help.zig, tests/cli.sh, README.md
- VERIFIED: 2026-12-13
- IMPLEMENTS: e2z4c29cg2bb
- UPDATED: 2026-12-22T00:46:02.522Z
- ACTION: {"id":"kcd7wfje4mt6","action":"create","statement":"c0bd37118a0e39a0bbefdbd09eb8aca36febb773c55af1c5edddef6a57fccd49","created":{"at":"2026-12-12T18:17:55.467Z"},"data":{}}
- ACTION: {"id":"zkx82ab76gnn","action":"edit","statement":"983b686460c915b3d25d204930b74da663a67faf3188d3c95b3a13d9f216cd03","created":{"at":"2026-12-22T00:46:02.522Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-kcd7wfje4mt6","action":"close","statement":"983b686460c915b3d25d204930b74da663a67faf3188d3c95b3a13d9f216cd03","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let users control which projects contribute evidence automatically and choose a different search scope for one command.

## Acceptance criteria

- Git can carry suggested connections. Only connections explicitly enabled by the local user grant access. Connections are directional and follow one hop by default. Explicit transitive searches respect a depth limit.
- The [unified search command](../wd7009ta144k/RECORD.md) supports `--local`, `--project` and `--global` as of [Phase 3](../68fpr0d77qv2/RECORD.md). Add `--connected` and settle how automatic retrieval should work now that the separate `context` command is gone.
- `ls`, `ready` and `resume` stay local. Each lookup stays inside its selected project root.

## Resolution

Ordinary searches start local. Run `project scope connected` to include direct connections automatically in this checkout. An explicit scope overrides that choice for one search. Run `project scope local` to restore the default without disabling the connections.

Only `project connections` reads the suggested IDs in `.lorebin/connections`. The registry keys enabled connections and the default search scope by source checkout and project ID. A new clone or independent fork starts with neither. The target project ID resolves to the selected checkout at query time.

The search visits projects in breadth-first order. The first path to each project is the shortest, so later routes cannot reduce its remaining depth. Each selected checkout contributes to the same ranking and passage budget as in Phase 3.

## Search scopes

The fixture has three registered projects. Each has one matching record. A connects to B and B connects to C. Each matching project should appear once.

| Checkout | Search options | Expected projects |
|---|---|---|
| A | No options with the initial default | A |
| A | No options after `project scope connected` | A, B |
| A | `--local` | A |
| A | `--connected` | A, B |
| A | `--connected --depth 2` | A, B, C |
| A | `--project C` | C |
| A | `--global` | A, B, C |
| B | `--connected` | B, C |
| C | `--connected` | C |
| Fresh clone of A | `--connected` | A |

## Verification

On macOS, `zig build test`, `zig build test -Doptimize=ReleaseSafe` and `sh tests/smoke.sh zig-out/bin/lorebin` passed. The CLI fixture checked the scope table, a cycle, a missing intermediate checkout and a preferred checkout with different permissions. A Git clone received the suggested ID and no access. With automatic connected search enabled, `ls`, `ready` and `resume` stayed local.

In a separate five-project cycle, depths 1, 2, 3 and 4 returned 2, 3, 4 and 5 distinct projects. A second route reached the fourth project in two hops. A depth of 100000 still returned five projects.

With a registry created by the Phase 3 build, local, named and global searches returned byte-identical JSON before and after the upgrade. Forgetting the source checkout cleared its scope and connections. A local search still worked when the registry directory was unavailable. The Linux and Windows x86_64 builds cross-compiled. I did not run them on those platforms.
