# Implement model-free semantic search in lorebin context

- TYPE: task
- STATUS: OPEN
- TAGS: retrieval
- FILES: src/index.zig, src/retrieval.zig, tests/cli.sh, README.md
- DEPENDS-ON: 20261212-75p2gw0bq7

## Objective

Improve `lorebin context` so a developer who knows a symptom can find the task that explains it. Use the existing Markdown records, their links and SQLite FTS5. Keep `lorebin search` literal and preserve the current CLI and JSON interface. The feature must work offline without embeddings, a separate vocabulary file, a daemon or new runtime dependencies.

## Findings

In the original `tests/zenv` fixture, `context reinstall` misses the task that `context reinstalls` finds. A question such as "why does the installer fetch a second copy" matches both records on common words alone. Adding a sentence about duplicate installations to a temporary copy of the task makes "second copy" find it. Stemming alone cannot recover every paraphrase. Measure the effect of better records separately from changes to the retrieval algorithm.

`src/index.zig` builds an OR query over literal terms. `src/retrieval.zig` already prioritizes full references and exact file matches, expands explicit links in both directions by one hop, follows supersession chains and limits output to whole passages. Its passage filter checks literal substrings, so a match from normalization can disappear during excerpt selection.

## Implementation plan

1. Normalize English word forms for `context`, split identifiers at case changes, underscores and hyphens, and downweight common words. Retain the original identifiers, paths, versions and technical terms. Keep literal matches available and leave `search` unchanged.
2. Preserve exact ID and file priority. Rank title and tag matches highly, then relevant symptoms, findings, resolutions and general prose. Keep explicit links available as evidence and use shared files and tags as weaker signals. Bound relationship expansion so a popular tag cannot fill the result list.
3. Use the matching passages when spending `--max-bytes`. Explain normalized terms and relationship matches accurately in text and JSON. Preserve deterministic tie breaking, source order within records, supersession, omission counts and project isolation.
4. Cover the new behavior in automated tests and document it in `README.md`. Update the single Lorebin skill if its retrieval guidance needs to change.

## Acceptance criteria

Compare the current binary and the new implementation on the same records and queries. Include expected IDs, plausible distractors, unrelated queries, identifiers, full references, file matches, linked evidence and tight byte budgets. Report how often the expected record is in the first three results, how many irrelevant results appear, query latency, index size and release binary size. Record the platform, build mode, dataset, run count and any trade-offs. Run `zig build test --summary all` and check literal search, JSON output and cache rebuilds for regressions.

## Next step

Capture baseline results with the current release and build a small set of queries with expected records before tuning any weights. Start with `zig-out/bin/lorebin --root tests/zenv context reinstall` and compare it with `context reinstalls`. Include unrelated records so a correct first result is meaningful.
