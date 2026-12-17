# When to filter ranked searches by tag in SQLite

- TYPE: finding
- CREATED: 2026-12-15T21:32:51.860Z
- UPDATED: 2026-12-15T21:32:51.860Z
- TAGS: performance
- FILES: src/index.zig, src/preview.zig
- SOURCE: 8z90c28yemj8

Check how many text hits and tag rows a search has before building a set of tagged documents. A common tag can cost more to enumerate than a rare word costs to search. On 100,000 generated tasks, unconditional tag filtering turned a 2 ms search for five matches into a 12 ms search when every task had the tag.

For simple queries with at least 128 hits, use the tag index to check whether the tag has at most 2,048 rows. Only then build the set. Keep the text search as the outer loop. In SQLite, the unary plus on docs.rowid keeps the IN clause from driving a separate full-text lookup for each tagged document. Skip this shortcut when a file or link can bring in other records.

In alternating ReleaseSafe runs on arm64 macOS, the two-word search for "cache timeout" with a tag on about 1% of the tasks fell from 258 ms at 895c03f to 13 ms with the combined changes. The five-hit search with a tag on every task still took 2 ms. Recheck both distributions when changing the plan or updating SQLite.
