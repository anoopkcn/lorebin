# Investigate project identity across clones, worktrees and forks

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.554Z
- SOURCE: xaxm33vpq51m, wyggq9cprb27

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

The [checkout decision](../e2z4c29cg2bb/RECORD.md) selects one checkout per project for external reads. The [registry task](../5ywm12hwfgj2/RECORD.md) implements selection and explicit fork identities.
