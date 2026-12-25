# Resolve each project to one checkout and split forks explicitly

- TYPE: rule
- CREATED: 2026-12-12T22:27:05.194Z
- SOURCE: 50br4y8t88vw
- ACTION: {"id":"e2z4c29cg2bb","action":"create","statement":"dd14956e3761fe43c3c91c45c72d2d9a2d4458a399c2a98aaba1f22677db4661","created":{"at":"2026-12-12T22:27:05.194Z"},"data":{}}

## Decision

A project can have several registered checkouts on one machine. Keep paths and the user's preferred checkout in the local registry. A command in a checkout uses that checkout. An explicit `--root DIR` selects exactly that directory.

For an external read, use the preferred checkout or, if no preference exists, the only available checkout. Report ambiguity with the candidate paths when several qualify. If the preferred checkout disappears, report it as unavailable until the user chooses another or removes the preference. Registering another checkout never changes the preference. Follow a move only when Lorebin can identify the same checkout.

Search each project once. Resolve qualified sources in the same checkout and report a missing record there. Keep one local inbox per project ID and accept suggestions only into the receiving checkout selected by the working directory or `--root`.

Clones, linked worktrees and contributing forks keep the committed project ID. When maintainers want independent records and decisions, `lorebin project fork` assigns a new ID and records the previous project ID. Keep record IDs intact. The new project inherits no local connections or inbox permissions.

## Rationale

Two checkouts can disagree even at the same commit. Searching all of them would repeat identical records and could present contradictory task states. Choosing the most recently used checkout would let an unrelated agent redirect another project's reads. A stable preference can miss branch-specific work, so use an explicit root to inspect it. A remote URL or a branch name cannot tell us whether maintainers intend a fork to be independent.
