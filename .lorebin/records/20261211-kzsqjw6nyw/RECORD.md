# Measure search cost as the number of records grows

- TYPE: task
- STATUS: OPEN
- TAGS: performance
- FILES: src/Catalog.zig, src/index.zig

## Findings

`Catalog.load` reads and parses each record before `index.refresh` compares revisions in SQLite. An unchanged index avoids rewriting rows, but each search still reads the Markdown. The cost of this work has not been measured.

## Next step

Use a ReleaseSafe build and generated Markdown in a temporary project. Compare the first search, a repeat with no changes and a search after editing one record at 100, 1000 and 10000 records. Record the machine, filesystem, Zig and SQLite versions, run count and median elapsed time. Check result IDs and excerpts before recommending a cache change.
