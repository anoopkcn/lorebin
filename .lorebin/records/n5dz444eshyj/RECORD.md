# Terra requested all 16 notes but stopped doing so with 1016 notes

- TYPE: observation
- CREATED: 2026-12-18T02:17:07.909Z
- UPDATED: 2026-12-18T03:26:22.255Z
- FILES: tests/benchmark/sessions/results.json
- SOURCE: yvhbf3s5f4zs
- COMMAND: node tests/benchmark/sessions/report.cjs
- METRIC: smallReadAll=24
- METRIC: largeReadAll=0
- METRIC: largeMarkdownCorrect=12
- METRIC: largeRecallCorrect=11
- METRIC: largeMarkdownCalls=32
- METRIC: largeRecallCalls=44

With 1,016 notes, Terra made 44 calls with automatic recall and 32 with Markdown alone. The latency miss occurred even though the correct measurement was in the prompt. The model also got one latency answer wrong with recall at 16 notes. Neither result isolates why the agent made the error.

## Applicability

Six synthetic questions, each run twice per setup with gpt-6.1-terra. The follow-up added 1000 sandbox notes to both sets of 16 Markdown files. Read all counts successful cat commands requesting notes/*.md.
