# Keep the measurement available when a recommendation is superseded

- TYPE: finding
- CREATED: 2026-12-17T02:12:19.409Z
- UPDATED: 2026-12-17T02:12:43.763Z
- FILES: tests/agents/handoff/COMPARISON.md, tests/agents/handoff/findings.json
- SOURCE: pwyvjzgj7esz

## Findings

A policy change can hide a measurement that is still true about the past. Keeping the measurement in a separate note made it possible to retrieve the current policy and the original evidence in the same search.

In the [automatic retrieval study](/tests/agents/handoff/COMPARISON.md), both engines found the right note first for all four questions. What happens when the advice in that note expires? I checked this locally in two disposable copies of the [upload worker](/tests/agents/handoff/workload.cjs). No model sessions were involved in these checks.

## Reproduction

The worker at `a82c5cc` allows three attempts. Its parent allows two. The [incident report](/tests/agents/handoff/findings.json) counted 89 successes on the third attempt. In each copy I restored the parent's `settings.json` after recording the three-attempt recommendation with `--verified now --input settings.json`.

Before I recorded a replacement, ordinary local search returned the old advice without a warning. Both `show ID --evidence` and `show --stale` detected the changed input. That change warrants checking whether the advice still applies. It leaves the historical count intact.

I then used a note titled "Use two tries for new uploads" to replace "Retain the third upload attempt" with `--supersedes`. I asked "Should we retain the third upload attempt for new uploads?" and "How many third-attempt successes were in the original window?"

| Record layout | Current policy query | Historical count query |
| --- | --- | --- |
| The old note contained both the recommendation and the count. | Only the replacement appeared. | Only the replacement appeared. The count was reachable through the old ID. |
| A separate note contained the measurement. Both recommendations linked to it with `--source`. | The new recommendation came first and the measurement came second. | The measurement came first and the new recommendation came second. |

In the combined case, SQLite BM25 ranked the retired note first on both queries. Lorebin showed the replacement and identified which note it superseded. These examples used different titles and document boundaries. They show what was retrievable. They do not measure whether an agent would follow a bad recommendation.

## Lessons from the interview

In [Syntax episode 1064](https://syntax.fm/show/1064/stop-writing-markdown-for-your-ai/transcript), Lauren Tan describes how her team responds to recurring agent mistakes. These are possible applications to Lorebin.

- [At 01:13](https://www.youtube.com/watch?v=oUxt3qG3QvE&t=73s) Tan describes adding lint checks or changing an error-prone API. A failure record can point to the regression test that now prevents the mistake and explain why it exists.
- [At 07:43](https://syntax.fm/show/1064/stop-writing-markdown-for-your-ai/transcript#t-463) she discusses rules that fit one bug too closely. [At 08:36](https://www.youtube.com/watch?v=oUxt3qG3QvE&t=516s) she describes how a shortcut can outlive its justification. Test a new instruction against the original failure and a nearby case where applying it would be wrong.
- [At 15:29](https://www.youtube.com/watch?v=oUxt3qG3QvE&t=929s) a filename identifies code where a lint rule forbids allocations. Use the paths in `why --staged` to surface a relevant test and a prior measurement when a change touches that code.
- [At 26:05](https://syntax.fm/show/1064/stop-writing-markdown-for-your-ai/transcript#t-1565) Tan describes saving tokens by moving repeatable work into deterministic checks. The [historical study](/tests/agents/history/RESULTS.md) counted 142 history calls across eight empty sessions. An explicit empty-store result could help. A search with no hits cannot distinguish an empty store from a populated store with no relevant match.

## Next experiment

Keep the ranked files and context budget fixed. Compare readers who see the source metadata with readers who also receive a short summary of the checks Lorebin can perform. Include unchanged inputs, a changed input, an explicit replacement and conflicting replacements. Score whether the reader preserves the old measurement, identifies the current policy and calls for another check only when the evidence warrants one. Count unnecessary lookups and missed warnings.
