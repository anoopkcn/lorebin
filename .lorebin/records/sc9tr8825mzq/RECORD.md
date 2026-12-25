# List similar open tasks when creating a task

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:36:41.626Z
- TAGS: agents, workflow
- FILES: src/main.zig, src/index.zig, src/ContextQuery.zig, src/help.zig, tests/cli.sh, README.md, website/docs/index.html, skills/lorebin/SKILL.md, DESIGN.md
- VERIFIED: 2026-12-13
- SOURCE: wd7009ta144k, 5xpd9pvgp7gm
- ACTION: {"id":"sc9tr8825mzq","action":"create","statement":"f5f1bd481899cc40c94be62d605f41cc70ecb8ef6f0d012977a776eb570394e7","created":{"at":"2026-12-12T18:36:41.626Z"},"data":{}}
- ACTION: {"id":"import-sc9tr8825mzq","action":"close","statement":"f5f1bd481899cc40c94be62d605f41cc70ecb8ef6f0d012977a776eb570394e7","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

When asked with `lorebin new --similar`, show up to three similar open tasks so the reader can spot duplicate work. Keep creation noninteractive and preserve the output that scripts use.

## Findings

In Lorebin 0.4.1, `new` accepts repeated `--file` options. Ranked `search` accepts one file per query, includes connected projects by default and can return closed tasks, notes, decisions and linked records. `src/ContextQuery.zig` scores text. The search query in `src/index.zig` has no task type or status filter.

## Background

In [Lauren Tan's interview](https://www.youtube.com/watch?v=JpZvKcq_OPQ), separate agents working on related bug reports duplicated each other's work and missed the shared cause. Scripts that file tasks from outside reports can create the same problem.

## Resolution

The maintainer chose an opt-in lookup. `new --similar` saves the task and then refreshes the local index. It ranks other open tasks, including blocked ones, by shared files and title matches. It uses the search tokenizer and title scoring, ignores matches confined to body text or links, and reports at most three distinct IDs. Plain `new` skips the lookup.

In text mode the reasons go to stderr and stdout still contains just the new ID. With `--json`, `.result.similar` holds the matches. A lookup failure leaves the task saved and returns `null` for that field.

## Verification

`zig build test --summary all` passed. CLI fixtures cover text and JSON, repeated files, blocked tasks, exclusion of the new ID, a three-result limit, external edits, connected projects, missing indices and a failed lookup. The default command still creates a task without building an index.
