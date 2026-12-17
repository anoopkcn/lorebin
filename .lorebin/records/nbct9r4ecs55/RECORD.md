# list items from most recent to least recent and change the runction of --reverse

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-14T21:12:16.232Z
- FILES: src/main.zig
- FILES: src/index.zig
- FILES: src/help.zig
- FILES: tests/cli.sh
- FILES: README.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-14

## Resolution

The `list` command now shows records in descending ID order, newest first. Use `-r` or `--reverse` for the oldest first. Both directions apply the limit after filtering and sorting. Editing a record leaves its position unchanged. Inbox and outbox suggestions already used this order.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites each passed all 18 unit tests and both shell suites. The smoke test passed. With three records across two dates, the default, cached and Markdown fallback lists returned the same two newest or oldest matches for `--ready --file src/test.zig --tag repeat -n 2`. Editing the oldest record last did not change its position. The inbox also returned the newest suggestion with `-n 1` and the oldest with `-r -n 1`.
