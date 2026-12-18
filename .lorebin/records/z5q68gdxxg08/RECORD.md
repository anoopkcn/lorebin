# A fixed reader answered 23 of 48 engineering cases and met the citation rule on 17

- TYPE: observation
- CREATED: 2026-12-18T00:16:04.464Z
- UPDATED: 2026-12-18T00:16:04.464Z
- FILES: tests/benchmark/compare.cjs, benchmark/adapters/reader.cjs
- SOURCE: eg7s1j76z1nj
- COMMAND: node benchmark report tests/benchmark/runs/2026-12-18/*-answer.json --pack benchmark/packs/engineering.json
- METRIC: cases=48
- METRIC: correct=23
- METRIC: grounded=17
- METRIC: correctBefore=14
- METRIC: groundedBefore=13
- METRIC: markdownCorrect=11
- METRIC: markdownGrounded=11
- METRIC: gitCorrect=10
- METRIC: gitGrounded=4
- METRIC: lorebinTokens=8790
- METRIC: markdownTokens=8813
- METRIC: gitTokens=8639

The updated reader input changed in 15 cases. Correct answers rose from 2 to 12 in those cases and fell from 12 to 11 where the notes were identical. One response was invalid for Git and one for the updated retrieval, versus seven for Markdown and two for the earlier retrieval. All invalid responses were wrong. Reader times include network latency. These results do not measure autonomous coding sessions.

## Applicability

One gpt-5.4-nano-2026-03-17 answer per history and method. The reader saw the question and at most three synthetic notes with source numbers. Scores include correct abstentions. Git used recent matching commit messages. Markdown ranked files by word overlap.
