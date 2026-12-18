# Sonnet and Terra recovered prior measurements in 5 of 12 attempts with Git and 12 of 12 with Lorebin

- TYPE: observation
- CREATED: 2026-12-18T04:59:52.731Z
- UPDATED: 2026-12-18T04:59:52.731Z
- FILES: tests/benchmark/project/RESULTS.md, tests/benchmark/project/results.json
- SOURCE: 6r4dra50he69
- COMMAND: node tests/benchmark/project/report.cjs --out NEW_DIR
- METRIC: questions=30
- METRIC: sessions=180
- METRIC: attemptsPerSetup=60
- METRIC: records=137
- METRIC: gitPasses=53
- METRIC: lorebinPasses=60
- METRIC: guidePasses=60
- METRIC: gitMeasurements=5
- METRIC: lorebinMeasurements=12
- METRIC: guideMeasurements=12
- METRIC: lookupSessions=25
- METRIC: guidedLookupSessions=60
- METRIC: sonnetGitCalls=204
- METRIC: sonnetLorebinCalls=131
- METRIC: sonnetGuideCalls=129
- METRIC: terraGitCalls=130
- METRIC: terraLorebinCalls=90
- METRIC: terraGuideCalls=105
- METRIC: sonnetGitMs=503580
- METRIC: sonnetLorebinMs=351305
- METRIC: sonnetGuideMs=401861
- METRIC: terraGitMs=399882
- METRIC: terraLorebinMs=287197
- METRIC: terraGuideMs=359034

All seven extra passes were on six questions about previous experiments. The missing fields were explicit nulls. Every setup passed all 48 code reviews, investigations and checks for missing information. The guide increased lookup attempts with no further gain in accuracy. Calls and milliseconds above are totals across 30 attempts per model and setup. On questions passed in all three setups, median calls stayed at four for Sonnet and three for Terra. Median time moved in opposite directions.

## Applicability

One attempt per question, model and setup on the historical Lorebin project at f3bdf13. All setups used the same 315 commits after filtering the record tree. The guide was a prompt excerpt. Read-only tasks on one project do not establish a general speedup or measure code changes. Some figures survive only in the records.
