# Sonnet and Terra recovered prior measurements in 5 of 12 attempts with Git and 12 of 12 with Lorebin

- TYPE: note
- CREATED: 2026-12-18T04:59:52.731Z
- UPDATED: 2026-12-18T04:59:52.731Z
- FILES: tests/benchmark/project/RESULTS.md, tests/benchmark/project/results.json
- SOURCE: 6r4dra50he69
- COMMAND: node tests/benchmark/project/report.cjs --out NEW_DIR
- DATA: {"questions":30,"sessions":180,"attemptsPerSetup":60,"records":137,"gitPasses":53,"lorebinPasses":60,"guidePasses":60,"gitMeasurements":5,"lorebinMeasurements":12,"guideMeasurements":12,"lookupSessions":25,"guidedLookupSessions":60,"sonnetGitCalls":204,"sonnetLorebinCalls":131,"sonnetGuideCalls":129,"terraGitCalls":130,"terraLorebinCalls":90,"terraGuideCalls":105,"sonnetGitMs":503580,"sonnetLorebinMs":351305,"sonnetGuideMs":401861,"terraGitMs":399882,"terraLorebinMs":287197,"terraGuideMs":359034}

All seven extra passes were on six questions about previous experiments. The missing fields were explicit nulls. Every setup passed all 48 code reviews, investigations and checks for missing information. The guide increased lookup attempts with no further gain in accuracy. Calls and milliseconds above are totals across 30 attempts per model and setup. On questions passed in all three setups, median calls stayed at four for Sonnet and three for Terra. Median time moved in opposite directions.

## Applicability

One attempt per question, model and setup on the historical Lorebin project at f3bdf13. All setups used the same 315 commits after filtering the record tree. The guide was a prompt excerpt. Read-only tasks on one project do not establish a general speedup or measure code changes. Some figures survive only in the records.
