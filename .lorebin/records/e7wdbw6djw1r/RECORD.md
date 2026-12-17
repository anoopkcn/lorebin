# The review trial with one guide and grouped reads took 22 calls across three sessions

- TYPE: observation
- CREATED: 2026-12-17T19:40:03.458Z
- UPDATED: 2026-12-17T19:40:27.860Z
- FILES: skills/lorebin/SKILL.md, tests/agents/review/grouped.json, tests/agents/review/README.md
- SOURCE: zdvj5z7hzac9
- COMMAND: node tests/agents/review/results.cjs tests/agents/review/grouped.json
- METRIC: shellCalls=22
- METRIC: totalTokens=380710
- METRIC: uncachedInput=41424
- METRIC: checksPassed=6
- METRIC: checks=7

The [previous guide](/tests/agents/review/inbox.json) used 31 calls, 524,102 total tokens and 35,255 uncached input tokens. Across the [single-file trials](/tests/agents/review/README.md#one-guide-for-the-whole-workflow), fewer help lookups alone did not predict fewer tokens. The last guide grouped independent reads and showed both review checks together. The agent ran both checks before accepting the measurement and kept the decision pending. It saved the correct costs but returned nested objects where the audit expected integers.

## Applicability

One synthetic incident per guide with three fresh sessions on gpt-6-luna at low effort. The runner includes the guide in each prompt.
