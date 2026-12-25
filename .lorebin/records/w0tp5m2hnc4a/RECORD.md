# Read SQLite by default and sync external record changes explicitly

- TYPE: rule
- CREATED: 2026-12-15T02:43:28.905Z
- TAGS: performance
- FILES: src/sync.zig, src/Changes.zig, src/Project.zig, src/index.zig, tests/cli.sh, skills/lorebin/SKILL.md
- ACTION: {"id":"w0tp5m2hnc4a","action":"create","statement":"53ec11c1e06f31da32c07b2dd00c0668f461f6fd980013548717bd3d89a8c692","created":{"at":"2026-12-15T02:43:28.905Z"},"data":{}}

## Decision

Keep Markdown authoritative. Once an index exists, ordinary lists, searches, similarity checks and short ID or slug lookups read SQLite directly. Lorebin updates the affected entry when it saves a record. The first indexed lookup builds the complete index, and a pending save marker lets Lorebin recover from an interruption between publishing Markdown and updating SQLite.

The person or agent that changes Markdown outside Lorebin runs `lorebin sync ID` with one or more full record IDs. This includes deleted records. Run `lorebin sync` without IDs after a merge, branch switch or other changes of unknown scope. Each checkout owns its index. Until synchronization, an indexed lookup can disagree with `show` by full ID, which reads Markdown directly.

## Why

Checking the metadata of every record dominated the time for selective searches. An in-place file edit left both parent directory timestamps unchanged in a local test. A background watcher would add a process and platform-specific recovery. Explicit synchronization also works in projects that do not use Git.
