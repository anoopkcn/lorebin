# Filter by type when old tasks crowd out recent findings

- TYPE: fact
- CREATED: 2026-12-15T17:17:29.478Z
- UPDATED: 2026-12-20T04:05:41.363Z
- FILES: skills/lorebin/references/records.md, src/retrieval.zig
- SOURCE: w73r9vy801x4
- FILES: skills/lorebin/SKILL.md
- ACTION: {"id":"bw66ay91j7ez","action":"create","statement":"0e703ab93177c0b03a69bf7edea3998c422138dfdd32b447220ad1fb2c1e6bca","created":{"at":"2026-12-15T17:17:29.478Z"},"data":{}}

A file search can omit a relevant finding from the first five results even when its file association is correct. In the December review, closed tasks filled those places because older records won ties within a project. Raising the search limit or filtering by type revealed the missing results.

Use `lorebin list --records --updated --type finding --file PATH` for current findings on that file. Use `lorebin list --records --updated --all --file PATH` to include completed work and superseded records. Use `lorebin list --file PATH` for ongoing activity.

For symptom searches, put the symptom in the title. During the December review, two notes missed the first five results until their titles named the slow setup and the project files at risk.
