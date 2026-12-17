# When to filter ranked searches by tag in SQLite

- TYPE: finding
- CREATED: 2026-12-15T21:32:51.860Z
- UPDATED: 2026-12-15T21:32:51.860Z
- TAGS: performance
- FILES: src/index.zig, src/preview.zig
- SOURCE: 8z90c28yemj8

Check how many text hits and tag rows a search has before building a set of tagged documents. A common tag can cost more to enumerate than a rare word costs to search.

For simple queries with at least 128 hits, use the tag index to check whether the tag has at most 2,048 rows. Only then build the set. Keep the text search as the outer loop. In SQLite, the unary plus on docs.rowid keeps the IN clause from driving a separate full-text lookup for each tagged document. Skip this shortcut when a file or link can bring in other records.

Recheck both rare and common tags when changing the plan or updating SQLite.
