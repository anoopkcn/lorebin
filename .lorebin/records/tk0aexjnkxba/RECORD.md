# Evaluate the current project and keep each memory's timeline and exact revisions

- TYPE: rule
- CREATED: 2026-12-25T11:47:22.405Z
- UPDATED: 2026-12-25T11:47:22.405Z
- FILES: src/interfaces/cli/browse.zig, tests/temporal.sh
- SUBJECT: memory.lorebin.views
- DATA: {"exactRevisions":true,"project":"current","timeline":true}
- ACTION: {"id":"tk0aexjnkxba","action":"create","statement":"d32fdafbbec129e037875265440a2b8b6547f0a648cad763a31a420b0156d7c2","created":{"at":"2026-12-25T11:47:22.405Z","actor":"akc"},"data":{}}

Lorebin supports the current project view in TMP. Keep individual action timelines and saved revisions. Do not record or replay an ordered project history. When reading an exact revision, preserve its own actions and links and leave conclusions about other memories unset.

## Rationale

Standalone worktrees can share a project ID while their records diverge. A shared host coordinates its own publications. One saved revision cannot establish which versions of other memories were present when a decision was made.
