# Find recent notes when old tasks fill the file search results

- TYPE: finding
- CREATED: 2026-12-15T17:17:29.478Z
- UPDATED: 2026-12-15T17:17:29.478Z
- FILES: skills/lorebin/references/records.md, src/retrieval.zig
- SOURCE: w73r9vy801x4

A file search can omit a relevant note from the first five results even when its file association is correct. Brief search returns five matches by default. Closed tasks are eligible and older records win an otherwise equal score within one project. Raising the search limit or selecting notes reveals what was omitted.

Use `lorebin list --updated --type note --file PATH` for current notes on that file. Use `lorebin list --updated --all --file PATH` to include tasks and superseded records. For symptom searches, put the symptom in the note title. During the December review, two notes missed the first five results until their titles named the slow setup and the project files at risk.
