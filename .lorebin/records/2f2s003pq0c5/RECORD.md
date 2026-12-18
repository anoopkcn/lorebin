# All 12 sessions with notes recovered the expired export and none without notes did

- TYPE: observation
- CREATED: 2026-12-18T02:27:18.034Z
- UPDATED: 2026-12-18T03:26:22.185Z
- FILES: tests/benchmark/sessions/results.json
- SOURCE: yvhbf3s5f4zs
- COMMAND: node tests/benchmark/sessions/report.cjs
- METRIC: sessions=108
- METRIC: cases=6
- METRIC: repeats=2
- METRIC: filesCorrect=30
- METRIC: markdownCorrect=36
- METRIC: recallCorrect=35
- METRIC: expiredFiles=0
- METRIC: expiredMarkdown=6
- METRIC: expiredRecall=6

The first result on the expired export question contained the shipped image measurements. The agents also found them with plain Markdown. Automatic recall saved total time for Sonnet and Blablador and used more time for Terra. These runs do not test when to search, the cost of writing the evidence or implementing a fix.

## Applicability

Six synthetic read-only questions, three setups and two rounds each with Sonnet 5.5, GPT-6.1 Terra and Blablador alias-large. The harness supplied one automatic search on the same 16 notes. A single JSON object inside prose earned answer credit.
