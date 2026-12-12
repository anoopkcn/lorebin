# Serve search and context from structured SQLite records

- TYPE: task
- STATUS: OPEN
- FILES: src/index.zig, src/metadata.zig, src/sqlite.zig, src/retrieval.zig, src/Catalog.zig
- SOURCE: 20261212-rcqveb4420, 20261212-hwx56xdvtx

## Objective

Index record summaries, sections, file paths, tags and links alongside SQLite FTS5. Make both retrieval commands query these fields without parsing unchanged records. Preserve freshness checks, rankings, link traversal and the existing JSON format.
