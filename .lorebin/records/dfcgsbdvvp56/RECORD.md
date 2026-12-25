# Show open tasks by default and summarize current records in the terminal

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T17:22:53.001Z
- UPDATED: 2026-12-22T00:46:02.442Z
- FILES: src/main.zig, src/index.zig, src/List.zig, tests/cli.sh
- SOURCE: w73r9vy801x4
- FILES: src/Record.zig
- FILES: src/Suggestion.zig
- FILES: src/Registry.zig
- FILES: src/help.zig
- FILES: README.md
- FILES: skills/lorebin/references/records.md
- FILES: website/docs/index.html
- FILES: website/index.html
- VERIFIED: 2026-12-15
- IMPLEMENTS: 8134qvebzdgr
- ACTION: {"id":"dfcgsbdvvp56","action":"create","statement":"f1f7017961d834fafe1a77ab177791734e673c6d7584a9cd049c0046812adc36","created":{"at":"2026-12-15T17:22:53.001Z"},"data":{}}
- ACTION: {"id":"c5mzkyfqdzbr","action":"edit","statement":"77446491f374b4fd2e8e776fba6116e22bee5b42632b9f83b2cdb45dea35afaa","created":{"at":"2026-12-22T00:46:02.442Z","actor":"akc"},"data":{}}
- ACTION: {"id":"import-dfcgsbdvvp56","action":"close","statement":"77446491f374b4fd2e8e776fba6116e22bee5b42632b9f83b2cdb45dea35afaa","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

Keep the open task list easy to scan as agents record more findings. Preserve the mixed view with `list --current` and show counts in a terminal without changing piped or JSON output formats.

## Resolution

The default list selects open tasks, including blocked tasks. Use `--current` for the previous mixed view and `--all` for history. The default terminal view counts current records before applying the limit and includes the same suggestions as `list --inbox`. Filters, pipes and JSON omit the summary. Search and lookup still cover all record types.

## Verification

On macOS, Debug and ReleaseSafe each passed 28 unit tests and both shell suites. The smoke test, formatting check and whitespace check passed. The tests cover the index and Markdown fallback, superseded notes and decisions, blocked and closed tasks, limits and inbox states.

In a terminal, Hay showed zero open tasks, nine notes and one inbox item. zenv showed its single open task and counted nine notes. At 24 and 40 columns, the counts stayed with their labels. Piped output kept full IDs and JSON returned only the selected records.
