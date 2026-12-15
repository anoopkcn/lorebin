# Refresh the shared index when listing or searching records

- TYPE: decision
- CREATED: 2026-12-13T15:16:34.631Z
- TAGS: performance
- FILES: src/index.zig, src/Project.zig, src/metadata.zig, src/main.zig, tests/cli.sh
- SOURCE: cvssjqnyn8v9, ewvefgds3wtg

## Decision

Keep Markdown authoritative. Record saves publish the file atomically. `show` and `resume` read it directly. Before answering, `ls`, `ready` and `search` check for changes and update the same local SQLite index. A change made in an editor, through Git or by Lorebin takes the same path.

Use `search --cached` to skip file checks when a previous snapshot is sufficient. It can miss a newly closed task or show a deleted record. If there is no usable snapshot, the caller must run an ordinary query first. The default trades some search speed for current results without a separate synchronization step.

## Why keep the summary columns?

SQLite can filter tasks and check dependencies without reading the full Markdown. Keep the title, type, status and verification date with the ID, revision and file stamp. Store Markdown and the offsets used for ranking in a separate table so that listing tasks reads fewer pages.

## Measurements

On this arm64 Mac, a refresh of 100,000 unchanged records at `22ff615` took 127.16 ms. After a single edit it took 128.74 ms. These medians cover 11 runs of `search zircon --refresh --json`. Checking for changes accounted for most of the time even when there was no Markdown to parse.

The following medians compare seven alternating runs per command on the same [generated records](../sy4zby8j0r9z/bench.py). Both builds used Zig 0.17.1 in ReleaseSafe mode and separate warm indices. Each command ran in a new process. Search returned five matches as JSON. The outputs matched for each pair.

| Operation on 100,000 records | `22ff615` (ms) | Schema 9 (ms) |
|---|---:|---:|
| `ls` | 167.93 | 149.85 |
| `ready` | 168.33 | 152.20 |
| Search with file checks | 130.25 | 131.01 |
| Search without file checks | 3.08 | 2.85 |

The earlier build required `--refresh` for file checks. Schema 9 checks files by default and requires `--cached` to skip them. These measurements exclude the first index build and do not cover network filesystems.
