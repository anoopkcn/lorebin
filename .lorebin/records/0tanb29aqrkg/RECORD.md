# Coordinate agents without task claims in ready

- TYPE: note
- CREATED: 2026-12-13T19:40:25.821Z
- TAGS: agents, workflow
- FILES: src/index.zig
- SOURCE: byj6s71bhmwx

## Working from the same task list

`lorebin ready` lists unblocked tasks without reserving them. Two agents can see the same task, even in one directory. Agree on who takes each full task ID before starting work. Before reassigning a task, check with the previous assignee and read `lorebin resume ID` for the latest handoff.

When agents edit the same record, use the revision from `lorebin show ID --json` with `append --revision` or `close --revision`. If the command exits with code 5, reread the record and reconcile the edits. A successful write leaves other agents free to work on the task.

## Why claims are deferred

A claim stored in `RECORD.md` could hide work indefinitely if an agent stopped without releasing it. It would only coordinate agents sharing the same records directory. Separate project copies can have the same project ID and different task states, with or without Git.
