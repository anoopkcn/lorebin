# A fixed reader answered 23 of 48 engineering cases and met the citation rule on 17

- TYPE: note
- CREATED: 2026-12-18T00:16:04.464Z
- UPDATED: 2026-12-18T00:16:04.464Z
- FILES: tests/benchmark/compare.cjs, benchmark/adapters/reader.cjs
- SOURCE: eg7s1j76z1nj
- COMMAND: node benchmark report tests/benchmark/runs/2026-12-18/*-answer.json --pack benchmark/packs/engineering.json
- DATA: {"cases":48,"correct":23,"grounded":17,"correctBefore":14,"groundedBefore":13,"markdownCorrect":11,"markdownGrounded":11,"gitCorrect":10,"gitGrounded":4,"lorebinTokens":8790,"markdownTokens":8813,"gitTokens":8639}
- ACTION: {"id":"z5q68gdxxg08","action":"create","statement":"064164950676e80aec9ed1b399eb92c1b5b15f14796a5fb767143e7f72e35ca5","created":{"at":"2026-12-18T00:16:04.464Z"},"data":{"command":"node benchmark report tests/benchmark/runs/2026-12-18/*-answer.json --pack benchmark/packs/engineering.json"}}

The updated reader input changed in 15 cases. Correct answers rose from 2 to 12 in those cases and fell from 12 to 11 where the notes were identical. One response was invalid for Git and one for the updated retrieval, versus seven for Markdown and two for the earlier retrieval. All invalid responses were wrong. Reader times include network latency. These results do not measure autonomous coding sessions.

## Applicability

One gpt-5.4-nano-2026-03-17 answer per history and method. The reader saw the question and at most three synthetic notes with source numbers. Scores include correct abstentions. Git used recent matching commit messages. Markdown ranked files by word overlap.
