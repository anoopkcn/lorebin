# Investigate project identity across clones, worktrees and forks

- TYPE: task
- STATUS: CLOSED
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Determine how Lorebin should resolve a shared project ID when several checkouts exist and when a fork should acquire an independent identity.

## Acceptance criteria

- Compare separate clones, linked Git worktrees on different branches, a moved checkout and a fork that still carries the original project ID.
- Explain how each option affects searches, duplicate results, source resolution and the destination of accepted suggestions. Cover cases where the available checkouts disagree.
- Document a recommendation and its trade-offs for review. Keep unresolved choices separate from approved project identity rules.

## Verification

At `3e37701`, two temporary clones, a linked worktree and a clone of a separate bare fork shared a manually committed project ID and the same Git commit. After local edits, `show` reported four different revisions for one task and the same revision for an untouched note. Closing the task in the second clone left it open in the worktree. A new record appeared only in the worktree where I created it.

Moving the second clone preserved its ID and closed task. Its old path failed until I put the fork there. That path then returned the open task despite matching both the project ID and Git commit. The CLI only read individual roots in this experiment.

## Resolution

The [checkout decision](../20261212-xxxptmgmjz/RECORD.md) selects one checkout per project for external reads. The [registry task](../20261212-rcqvbc1rya/RECORD.md) implements selection and explicit fork identities.
