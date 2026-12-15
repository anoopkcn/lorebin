# Decide whether ready should support task claims

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:36:41.736Z
- TAGS: agents, workflow
- FILES: src/main.zig, src/index.zig, src/Project.zig, src/Record.zig, DESIGN.md
- VERIFIED: 2026-12-13
- SOURCE: e2z4c29cg2bb, bmhhrt9nsbg9

## Objective

Decide whether agents using `lorebin ready` need a way to claim a task before starting work. The key question is whether those agents share the same `.lorebin/records/` directory.

## Findings

In Lorebin 0.4.1, `ready` lists open tasks whose dependencies are all closed tasks. It reserves nothing. `ready --cached` checks the local index and can miss external edits. The per-record lock protects a single write. It ends when the write finishes.

## Background

In [Lauren Tan's interview](https://www.youtube.com/watch?v=JpZvKcq_OPQ), multiple coordinators delegate tasks to agents. Two agents can independently choose the same task. The local design document, `DESIGN.md`, leaves coordination to the agents and defers expiring claims.

## Proposal considered

- A proposed `lorebin claim ID` would reread the record under the write lock and check the revision before setting `ASSIGNEE`. It would reject a conflicting claim even if both agents saw the task in `ready`.
- `ready` would hide claimed tasks, `ls` would still list them and `close` or `release` would clear the claim. The SQLite query and the Markdown fallback in `src/index.zig` would need the same rule.

## Limits

- A claim in `RECORD.md` could coordinate agents using one project directory with or without Git. Separate copies of a project, including clones and linked worktrees, can share a project ID while keeping separate records, locks and indices.
- An abandoned claim could hide work indefinitely. Lorebin has no stable agent identity for `ASSIGNEE` or rule for who may release someone else's claim.

## Resolution

The maintainer chose to defer task claims on 2026-12-13. `lorebin ready` continues to list unblocked tasks without reserving them. A local claim would leave separate copies uncoordinated and could hide abandoned work.

Use [the coordination note](../0tanb29aqrkg/RECORD.md) to divide work by task ID. Revisit claims if agents regularly duplicate work in the same records directory.

## Verification

In a plain directory without Git, two concurrent `ready --json` calls returned the same task and revision. Of two `append --revision` calls using that revision, one succeeded and one exited with code 5. The task remained visible in both `ready` and `ready --cached`.

Adding `ASSIGNEE` left the task visible in both `ready` and `ready --cached`. A stale `close --revision` failed with exit code 5. In two directories with the same project ID and no Git, closing the task unblocked its dependent only in the directory that saved the change.
