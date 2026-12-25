# Lorebin 0.16.5 accepted five kinds of record mistakes without a message

- TYPE: note
- CREATED: 2026-12-22T00:42:40.624Z
- UPDATED: 2026-12-22T00:42:40.624Z
- FILES: src/Catalog.zig, src/Record.zig, src/spelling.zig
- CONTEXT: lorebin=0.16.5
- ACTION: {"id":"j8vm9y4v7dsm","action":"create","statement":"0abd03d609fce09b1e7e0f9e3e3296a359b012ab417976370564cdf621904827","created":{"at":"2026-12-22T00:42:40.624Z","actor":"akc"},"data":{}}

Each case ran in an empty project with a build of 0.16.5, and every command exited with 0. An exception with rows set to text and another with the field row instead of rows were saved, and resolve returned both as valid answers. The subject csv.row was saved beside csv.rows without a suggestion. A rule that contradicted a note was missing from the doctor advice. Two rules could extend each other. Doctor reported nothing for a record with the retired field OVERRIDES and the misspelled field ASUMES.
