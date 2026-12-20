# should lorebin list show the count of different types of records and inbox items?

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-20T15:50:12.711Z
- UPDATED: 2026-12-20T17:26:13.310Z

## Resolution

In a terminal, `lorebin list` starts with one line showing the open task count and the number of items in the inbox. `lorebin list --records` shows the record total and counts by type, including closed tasks. When the breakdown would wrap, it shows just the total. Both summaries count items before `--limit`. Filters, pipes, quiet mode and JSON omit the summary line. All 62 tests passed, including checks for a narrow terminal, shared access, superseded records and the Markdown fallback.
