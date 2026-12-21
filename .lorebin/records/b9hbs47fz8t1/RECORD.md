# Let workers and editors add every memory type and editors approve suggested rules

- TYPE: rule
- CREATED: 2026-12-21T21:53:51.716Z
- UPDATED: 2026-12-21T21:53:51.716Z
- FILES: src/coordination.zig, website/docs/index.html
- ACTION: {"id":"create","action":"create","revision":"95347f6400433d8d81a1f9f53174973777732a135598744264918f2713aa3c96","created":{"at":"2026-12-21T21:53:51.716Z","actor":"akc"},"data":{}}

On a shared project, workers and editors can add tasks, notes, facts and rules directly. Editors can approve suggested rules with --type rule. Only the owner can edit, replace or override an existing rule or approve a suggestion that does so. Read-only credentials cannot write.

## Rationale

Any agent or person should be able to add any type of item.
