# List similar open tasks when creating a task

- TYPE: task
- STATUS: OPEN
- TAGS: agents, workflow
- FILES: src/main.zig, src/ContextQuery.zig

## Objective

When `lorebin new` creates a task, list open tasks that match its title or files, so the agent can reuse an existing task instead of starting a duplicate. In Lauren Tan's interview ([video](https://www.youtube.com/watch?v=JpZvKcq_OPQ)), separate agents working on related bug reports duplicated each other's work and missed the shared cause. Duplicates become more likely once scripts file tasks from outside reports.

## Proposed behavior

- Run the same matching as `context`, with the new title as the query and the `--file` paths, restricted to open tasks. Show at most three matches with their reasons.
- Print the matches on stderr and in a `similar` field in `--json`. Keep stdout to the new ID alone, because scripts capture it with `id=$(lorebin new ...)`.
- Never prompt and never refuse to create the record.

## Open questions

- Should closed tasks appear too? They answer "how did we solve this before?" but do not cause duplicate work.
- Measure how much the search adds to `new` in a project with many records, and decide whether an option should skip it.

## Acceptance criteria

- Creating a task whose title matches an open task lists that task on stderr. Creating an unrelated task prints nothing extra.
- `id=$(lorebin new ...)` still captures only the ID.

## Verification

Run `zig build test` with CLI fixtures for a matching title, a matching file, an unrelated task and `--json` output.

## Next step

Read how `new` creates records in `src/main.zig` and check whether `ContextQuery` can be limited to open tasks.
