# Agents passed 6 of 12 attempts with Git and 8 of 12 with project records

- TYPE: note
- CREATED: 2026-12-18T03:19:08.726Z
- UPDATED: 2026-12-22T00:46:02.966Z
- FILES: tests/benchmark/history/results.json, tests/benchmark/history/RESULTS.md
- SOURCE: 4xzvzev48wmj
- COMMAND: node tests/benchmark/history/report.cjs
- DATA: {"sessions":24,"gitPasses":6,"withRecordsPasses":8,"explicitLookups":7,"timeouts":5}
- PROMPTS: 6r4dra50he69
- ACTION: {"id":"create","action":"create","revision":"ff508535cab46917516498d1ca758954064e676e6bf5cf80554190cf7a775971","created":{"at":"2026-12-18T03:19:08.726Z"},"data":{"command":"node tests/benchmark/history/report.cjs"}}
- ACTION: {"id":"9ct5xj7qdpdm","action":"edit","revision":"9355040692d3a6720f374a6f8d0ce0217dd3b7a53f22f15b5bfb25f5f6a0d1bd","created":{"at":"2026-12-22T00:46:02.966Z","actor":"akc"},"data":{}}

Agents explicitly looked for records in seven of the twelve sessions that had them. Sonnet accounted for both extra passes without an explicit lookup on either code change. Blablador opened the SQLite finding and answered in 45 seconds. Its Git-only attempt reached 180 seconds. Elapsed time and tool calls varied across the five pairs that passed both ways. A timed-out reporting patch passed the independent tests but missed the deadline.

## Applicability

One pair per model and task on three historical Lorebin checkouts. Both setups had the same filtered Git history. Blablador used a stricter write policy in the last run. Excluding that pair gives 6 of 11 and 8 of 11.
