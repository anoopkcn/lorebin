# List similar open tasks when creating a task

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:36:41.626Z
- TAGS: agents, workflow
- FILES: src/main.zig, src/index.zig, src/ContextQuery.zig, src/help.zig, tests/cli.sh, README.md, website/docs/index.html, skills/lorebin/SKILL.md, DESIGN.md
- VERIFIED: 2026-12-13
- SOURCE: wd7009ta144k, 5xpd9pvgp7gm, bmhhrt9nsbg9

## Objective

When asked with `lorebin new --similar`, show up to three similar open tasks so the reader can spot duplicate work. Keep creation noninteractive and preserve the output that scripts use.

## Findings

In Lorebin 0.4.1, `new` accepts repeated `--file` options. Ranked `search` accepts one file per query, includes connected projects by default and can return closed tasks, notes, decisions and linked records. `src/ContextQuery.zig` scores text. The search query in `src/index.zig` has no task type or status filter.

## Background

In [Lauren Tan's interview](https://www.youtube.com/watch?v=JpZvKcq_OPQ), separate agents working on related bug reports duplicated each other's work and missed the shared cause. Scripts that file tasks from outside reports can create the same problem.

## Resolution

The maintainer chose an opt-in lookup. `new --similar` saves the task and then refreshes the local index. It ranks other open tasks, including blocked ones, by shared files and title matches. It uses the search tokenizer and title scoring, ignores matches confined to body text or links, and reports at most three distinct IDs. Plain `new` skips the lookup.

In text mode the reasons go to stderr and stdout still contains just the new ID. With `--json`, `.result.similar` holds the matches. A lookup failure leaves the task saved and returns `null` for that field.

## Measurements

I timed ReleaseSafe binaries built with Zig 0.17.1 on arm64 macOS 27.2.1 using the [record generator](../sy4zby8j0r9z/bench.py). Each cell gives the median milliseconds for seven CLI calls after a warmup. I alternated the order of the builds, closed each generated task between calls and removed the temporary index before each run in the unindexed cases. Each call created `Recheck cache` with `--file src/file2.zig --json`.

| Starting records | Existing index | Prior `new` (ms) | Plain `new` (ms) | `new --similar` (ms) |
|---:|---|---:|---:|---:|
| 1,000 | No | 2.28 | 2.25 | 25.97 |
| 1,000 | Yes | 2.83 | 2.78 | 10.09 |
| 10,000 | No | 2.38 | 2.26 | 244.31 |
| 10,000 | Yes | 3.03 | 2.96 | 19.40 |

## Verification

`zig build test --summary all` passed. CLI fixtures cover text and JSON, repeated files, blocked tasks, exclusion of the new ID, a three-result limit, external edits, connected projects, missing indices and a failed lookup. The default command still creates a task without building an index.
