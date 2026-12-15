# Read SQLite by default and sync external record changes explicitly

- TYPE: decision
- CREATED: 2026-12-15T02:43:28.905Z
- TAGS: performance
- FILES: src/sync.zig, src/Changes.zig, src/Project.zig, src/index.zig, tests/cli.sh, skills/lorebin/SKILL.md
- SUPERSEDES: bmhhrt9nsbg9

## Decision

Keep Markdown authoritative. Once an index exists, ordinary lists, searches, similarity checks and short ID or slug lookups read SQLite directly. Lorebin updates the affected entry when it saves a record. The first indexed lookup builds the complete index, and a pending save marker lets Lorebin recover from an interruption between publishing Markdown and updating SQLite.

The person or agent that changes Markdown outside Lorebin runs `lorebin sync ID` with one or more full record IDs. This includes deleted records. Run `lorebin sync` without IDs after a merge, branch switch or other changes of unknown scope. Each checkout owns its index. Until synchronization, an indexed lookup can disagree with `show` by full ID, which reads Markdown directly.

## Why

Checking the metadata of every record dominated the time for selective searches. An in-place file edit left both parent directory timestamps unchanged in a local test. A background watcher would add a process and platform-specific recovery. Explicit synchronization also works in projects that do not use Git.

## Measurements

On an arm64 Mac with Zig 0.17.1 in ReleaseSafe mode, I compared the default commands at `56f3755` and with this change. I used the generator from task sy4zby8j0r9z with 10,000 records and a warm index. These are medians of 11 alternating runs in fresh processes. The list and search JSON matched byte for byte between builds.

| Command | Before | After |
|---|---:|---:|
| `search --local zircon --json` | 14.28 ms | 2.75 ms |
| `list --ready -n 10 --json` | 14.05 ms | 2.61 ms |

After a same-size edit to one matching file, a targeted sync took 3.05 ms and a full sync took 14.91 ms. Each reported one update and the next search returned the changed passage. These measurements cover local storage only.
