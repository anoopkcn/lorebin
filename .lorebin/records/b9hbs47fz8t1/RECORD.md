# Let workers and editors add every memory type and editors approve suggested rules

- TYPE: rule
- CREATED: 2026-12-21T21:53:51.716Z
- UPDATED: 2026-12-21T21:53:51.716Z
- FILES: src/coordination.zig, website/docs/index.html
- ACTION: {"id":"b9hbs47fz8t1","action":"create","statement":"3939217f560bc5b67b1237512d22e862202799f9f6ff753fed5ad05a2a11dd2e","created":{"at":"2026-12-21T21:53:51.716Z","actor":"akc"},"data":{}}

On a shared project, workers and editors can add tasks, notes, facts and rules directly. Editors can approve suggested rules with --type rule. Only the owner can edit, replace or override an existing rule or approve a suggestion that does so. Read-only credentials cannot write.

## Rationale

Any agent or person should be able to add any type of item.
