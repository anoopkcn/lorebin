# Score context ranking against a fixed set of queries

- TYPE: task
- STATUS: OPEN
- TAGS: retrieval, acceptance
- FILES: src/retrieval.zig, src/ContextQuery.zig
- SOURCE: 20261212-rcqveb4420, 20261212-rcqvjgppke

## Objective

Give `context` a quality score, so that a ranking change can be judged by a number instead of by reading results. Phase 1 benchmarks speed, and Phase 3 adds a "small preference for local evidence" whose weight cannot be set well without such a score. In Lauren Tan's interview ([video](https://www.youtube.com/watch?v=JpZvKcq_OPQ)), agents improve something step by step against a score ("hill climbing"), and Lauren described building skills without a measure as "flying blind".

## Proposed approach

- Copy a set of this repository's closed records into a fixed test project, so the score does not change when new records are added.
- For about 20 of them, write the query a reader would type before knowing the cause, with or without `--file`, and the record that should appear in the top three.
- Report the share of queries whose expected record ranks in the top three, and the mean reciprocal rank.
- Queries written by someone who has read the records tend to reuse their words. Write some from the symptoms or commit messages instead, and note which.

## Later

The design's handoff acceptance test gives a second agent only the repository and a task ID. It could become a repeatable check of `resume` and the skill, run by a script outside `zig build test` because it needs an agent.

## Acceptance criteria

- One command prints both scores for the fixed query set.
- The current scores are recorded in this task as the baseline.

## Verification

Run the scoring command twice on the same build and confirm identical output, since ties are broken by full ID.

## Next step

Choose the closed records to copy and write the first ten queries.
