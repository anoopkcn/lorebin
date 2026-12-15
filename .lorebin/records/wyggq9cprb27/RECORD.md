# Search connected projects independently and review shared suggestions locally

- TYPE: decision
- CREATED: 2026-12-12T18:12:49.903Z
- SOURCE: xaxm33vpq51m

## Decision

Query each selected project's SQLite FTS5 index independently and merge the results in one lorebin process. This keeps projects usable on their own and lets developers find prior work without remembering where it happened. Keep the existing SQLite dependency and leave Xapian out of the build.

## Identity and connections

Generate a persistent `p-<HUID>` in `.lorebin/id` during `lorebin init` for new projects. Give existing projects an explicit upgrade path so ordinary reads leave the working tree clean. Keep record IDs unchanged.

Register projects locally on use and provide commands to discover and remove registry entries. Store checkout paths outside repositories so moves and renames preserve shared references. A repository can suggest connections through Git. Each user explicitly enables them locally, so cloning a repository alone grants no access to other projects.

Connections are directional. Follow direct connections by default. Allow an explicit depth limit for transitive searches.

## Search scope and ranking

- By default, `context` searches the current project and its directly connected projects.
- By default, `search` stays local. Use `--connected` to include connected projects or `--global` to search all registered projects.
- Both commands support `--local` and `--project` for explicit scope.
- Keep `ready`, `ls` and `resume` local. Keep `ref` local unless the caller qualifies the reference.

Identify the originating project on each result. Rank evidence by relevance with a small preference for local results. Apply one shared `context` passage budget after ranking so adding projects does not multiply the budget.

Optimize incremental freshness checks and benchmark them before considering stale results. A direct index query can miss edits to Markdown files made outside lorebin.

## References and contributions

Allow cross-project `SOURCE` references and preserve provenance with `ORIGIN` on accepted contributions. Distinguish an unavailable project from a missing record in an available project. Keep `SUPERSEDES` local and defer cross-project `DEPENDS-ON`.

Allow discovery and suggestions over explicitly authorized connections. The receiving project's policy controls who can accept suggestions. Store each suggestion once in a persistent machine-local SQLite table outside the repositories. The `inbox` and `outbox` views expose the same row by recipient and sender project ID. Rebuilding search indices must preserve suggestions.

A pending suggestion stays out of `ready`. Dismissal leaves both working trees untouched. Acceptance creates a self-contained Markdown task or note in the receiving project that remains useful if the source project becomes unavailable.
