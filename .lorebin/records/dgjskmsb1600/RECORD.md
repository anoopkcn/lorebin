# Check records for silent mistakes without adding types or verbs

- TYPE: rule
- CREATED: 2026-12-22T00:21:57.987Z
- UPDATED: 2026-12-22T00:21:57.987Z
- EXTENDS: 7yrhfm961h9w
- FILES: src/Catalog.zig, src/Record.zig, src/spelling.zig
- ACTION: {"id":"create","action":"create","revision":"6751b1ad4a60b0d601c827b823101229f0c4d9c1839cbbd6df6eb30fd8fbfa01","created":{"at":"2026-12-22T00:21:57.987Z","actor":"akc"},"data":{}}

An exception must have the same top-level data fields and value types as the rule it extends. Saving checks this only when the exception changes, so a rule can change first and its exceptions afterwards. Doctor reports exceptions left behind. An unknown field is a problem if it looks misspelled or points to a record, and advice otherwise, because authors may keep their own fields. A name that differs by one letter only prints a suggestion and never blocks a save.

## Rationale

Mistakes that Lorebin accepted silently were the real gaps. More types, required schemas or truth checks would add upkeep without catching them.
