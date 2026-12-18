# Agents passed 6 of 12 attempts with Git and 8 of 12 with project records

- TYPE: observation
- CREATED: 2026-12-18T03:19:08.726Z
- UPDATED: 2026-12-18T03:26:22.124Z
- FILES: tests/benchmark/history/results.json, tests/benchmark/history/RESULTS.md
- SOURCE: 4xzvzev48wmj
- COMMAND: node tests/benchmark/history/report.cjs
- METRIC: sessions=24
- METRIC: gitPasses=6
- METRIC: withRecordsPasses=8
- METRIC: explicitLookups=7
- METRIC: timeouts=5

Agents explicitly looked for records in seven of the twelve sessions that had them. Sonnet accounted for both extra passes without an explicit lookup on either code change. Blablador opened the SQLite finding and answered in 45 seconds. Its Git-only attempt reached 180 seconds. Elapsed time and tool calls varied across the five pairs that passed both ways. A timed-out reporting patch passed the independent tests but missed the deadline.

## Applicability

One pair per model and task on three historical Lorebin checkouts. Both setups had the same filtered Git history. Blablador used a stricter write policy in the last run. Excluding that pair gives 6 of 11 and 8 of 11.
