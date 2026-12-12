# Investigate project identity across clones, worktrees and forks

- TYPE: task
- STATUS: OPEN
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Determine how Lorebin should resolve a shared project ID when several checkouts exist and when a fork should acquire an independent identity. No checkout preference or fork policy has been approved.

## Acceptance criteria

- Compare separate clones, linked Git worktrees on different branches, a moved checkout and a fork that still carries the original project ID.
- Explain how each option affects searches, duplicate results, source resolution and the destination of accepted suggestions. Cover cases where the available checkouts disagree.
- Document a recommendation and its trade-offs for review. Keep unresolved choices separate from approved project identity rules.

## Verification

Use temporary Git repositories with a shared project ID and divergent Markdown records. Record which checkouts each proposed policy would read or modify, including when a previously registered path disappears. Distinguish observed Git behavior from proposed Lorebin behavior.

## Next step

Create two clones and a linked worktree from a temporary project. Edit the same record differently in each and use the example to compare lookup and acceptance policies with the [registry task](../20261212-rcqvbc1rya/RECORD.md).
