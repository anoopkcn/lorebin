# Separate index synchronization from Markdown change detection

- TYPE: decision
- CREATED: 2026-12-13T16:11:28.051Z
- TAGS: performance
- FILES: src/sync.zig, src/Changes.zig, src/index.zig, src/Project.zig, tests/cli.sh
- SUPERSEDES: 37ssbm0s7b5t

## Decision

Keep Markdown authoritative and the existing record directories intact. Once the checkout has a complete index, a Lorebin save updates only the record it just published. This lets an agent read its own writes immediately with `--cached`. The first `sync` or ordinary query builds the full index so that an earlier save cannot leave a partial index that looks complete.

An ordinary `ls`, `ready` or `search` checks for editor and Git changes. For a batch of local queries, `sync` runs that same check once and `--cached` skips it on subsequent queries. Cached results can miss external changes and writes interrupted after Markdown publication. A failed index update warns the caller and leaves the saved file in place. The next successful check repairs the index.

The synchronization policy decides when to check the files. The detector compares file metadata and content revisions. A directory timestamp alone cannot reveal an in-place edit to `RECORD.md`. Keeping these responsibilities separate lets us change how we detect edits without changing what each command promises.

## Measurements

On an arm64 Mac with Zig 0.17.1 in ReleaseSafe mode, I ran 11 alternating pairs of each command against a warm index of 10,000 [generated records](../sy4zby8j0r9z/bench.py). Each invocation started a new process. The output matched byte for byte within each pair. The table shows median times.

| Command | With file checks (ms) | With `--cached` (ms) |
|---|---:|---:|
| `ls` | 16.56 | 4.52 |
| `ready` | 16.64 | 4.72 |
| `search zircon --json` | 16.43 | 2.92 |

The search returned five matches. The first `sync` took 471 ms in one run. These figures describe a local filesystem and exclude any network filesystem.
