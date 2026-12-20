# Select one checkout for project reads and use project --fork for an independent identity

- TYPE: decision
- CREATED: 2026-12-20T04:06:25.514Z
- UPDATED: 2026-12-20T04:06:25.514Z
- FILES: src/Registry.zig, src/Project.zig, src/main.zig
- SOURCE: 50br4y8t88vw
- SUPERSEDES: e2z4c29cg2bb

A command inside a checkout uses that checkout. To target another directory explicitly, pass `--root DIR`. Use `lorebin project --list` to see registered checkouts and `lorebin project --prefer DIR` to select one for external reads.

For a lookup from another project, search each project once. Use its preferred checkout or the only available one. Report ambiguity when several qualify. If the preferred checkout disappears, report it as unavailable until the user chooses another or removes the preference. Registering another checkout leaves the preference intact. Resolve qualified sources in the same checkout.

Clones and contributing worktrees keep the committed project ID. Standalone checkouts have independent task queues. To coordinate workers, use the same `--root DIR` for queue commands or join a shared host with `project --join URL`. Use `project --connect PROJECT` for cross-project lookups.

Use `project --init` to start a new project and `project --upgrade` to assign a missing ID. Reserve `project --fork` for a deliberately independent project. It assigns a new ID, stores the previous one in `.lorebin/forked-from` and resets coordination history and permissions. Existing record IDs stay intact.

## Rationale

Two checkouts can disagree at the same commit. A stable preference keeps another worker's activity from redirecting reads. Explicit selection lets callers inspect a branch without changing the project's identity or queue.
