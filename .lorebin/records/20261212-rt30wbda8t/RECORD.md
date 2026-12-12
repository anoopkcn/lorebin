# Decide whether ready should support task claims

- TYPE: task
- STATUS: OPEN
- TAGS: agents, workflow
- FILES: src/main.zig, DESIGN.md

## Objective

Decide whether to bring forward a minimal way for an agent to claim a task. DESIGN.md ("Deferred features") postpones agent leases, so `lorebin ready` lists unblocked tasks without reserving them. In Lauren Tan's interview ([video](https://www.youtube.com/watch?v=JpZvKcq_OPQ)), more than ten coordinator agents each hand work to several agents. At that scale, two agents picking up the same task is one of the first failures.

## Proposal

- `lorebin claim ID` sets an `ASSIGNEE` property, using the existing per-record lock and revision check, and fails if another assignee is set.
- `ready` hides claimed tasks. `close` or a `release` command clears the claim.

## Limits

- A claim only coordinates agents working in the same directory. Each Git worktree and clone has its own copy of `.lorebin/records/`, so agents in separate worktrees, including isolated agent worktrees, see a claim only after it is committed and merged.
- An agent that stops without releasing its claim leaves the task hidden. Expiring claims is the lease feature the design postpones.
- Agents have no stable identity to write into `ASSIGNEE`.

## Open questions

- Do several agents work in one shared working tree in practice? If they mostly use separate worktrees, a claim adds little.
- The outcome needs maintainer approval: either a decision record that changes the deferral, or a note explaining why it stays deferred.

## Next step

Ask the maintainer how agents are run against this repository, then propose the outcome in this task.
