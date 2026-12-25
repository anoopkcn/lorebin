# Implement model-free semantic search in lorebin context

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T05:23:00.121Z
- TAGS: retrieval
- FILES: src/ContextQuery.zig, src/index.zig, src/Project.zig, src/Record.zig, src/retrieval.zig, tests/cli.sh, README.md, skills/lorebin/SKILL.md
- REQUIRES: weqyvgqnnzv9
- VERIFIED: 2026-12-12
- ACTION: {"id":"tn8s7yza9avh","action":"create","statement":"bf42896c56afed2cb207cb11e6789f6cb1a38aa2b1c79bc5b68cc9e7e82ee107","created":{"at":"2026-12-12T05:23:00.121Z"},"data":{}}
- ACTION: {"id":"import-tn8s7yza9avh","action":"close","statement":"bf42896c56afed2cb207cb11e6789f6cb1a38aa2b1c79bc5b68cc9e7e82ee107","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Improve `lorebin context` so a developer who knows a symptom can find the task that explains it. Use the existing Markdown records, their links and SQLite FTS5. Keep `lorebin search` literal and preserve the current CLI and JSON interface. The feature must work offline without embeddings, a separate vocabulary file, a daemon or new runtime dependencies.

## Findings

In the original `tests/zenv` fixture, `context reinstall` misses the task that `context reinstalls` finds. A question such as "why does the installer fetch a second copy" matches both records on common words alone. Adding a sentence about duplicate installations to a temporary copy of the task makes "second copy" find it. Stemming alone cannot recover every paraphrase. Measure the effect of better records separately from changes to the retrieval algorithm.

At `7e291b4`, `src/index.zig` built an OR query over literal terms. The passage filter checked literal substrings, so adding stems to candidate selection alone would have lost matching excerpts.

## Implementation plan

1. Normalize English word forms for `context`, split identifiers at case changes, underscores and hyphens, and downweight common words. Retain the original identifiers, paths, versions and technical terms. Keep literal matches available and leave `search` unchanged.
2. Preserve exact ID and file priority. Rank title and tag matches highly, then relevant symptoms, findings, resolutions and general prose. Keep explicit links available as evidence and use shared files and tags as weaker signals. Bound relationship expansion so a popular tag cannot fill the result list.
3. Use the matching passages when spending `--max-bytes`. Explain normalized terms and relationship matches accurately in text and JSON. Preserve deterministic tie breaking, source order within records, supersession, omission counts and project isolation.
4. Cover the new behavior in automated tests and document it in `README.md`. Update the single Lorebin skill if its retrieval guidance needs to change.

## Acceptance criteria

Compare the current binary and the new implementation on the same records and queries. Include expected IDs, plausible distractors, unrelated queries, identifiers, full references, file matches, linked evidence and tight byte budgets. Report how often the expected record is in the first three results, how many irrelevant results appear, query latency, index size and release binary size. Record the platform, build mode, dataset, run count and any trade-offs. Run `zig build test --summary all` and check literal search, JSON output and cache rebuilds for regressions.

## Resolution

`context` combines the existing literal index with a contentless FTS5 index using SQLite's English Porter tokenizer. Schema version 4 rebuilds both indexes from Markdown. The same tokenizer identifies original words for match reasons and byte-limited excerpts. The literal `search` command still uses the original index. No new runtime dependency is required.

An early version matched `dependencyList` against a task mentioning dependencies alone. Requiring all parts in the same record removed that false positive. Shared files and tags break ties among direct hits without introducing additional candidates. Explicit links and supersession still bring in related evidence.

## Verification

On Apple Silicon with macOS 27.2.1 and Zig 0.17.1, the Debug and ReleaseSafe test suites each passed all seven steps. The CLI tests cover stems, acronym and identifier boundaries, partial matches, ranking, explicit links, tight budgets, unchanged literal search, edits, deletions, read-only queries and identical JSON after a cache rebuild. All four release archives built. Only the macOS ARM64 executable ran. The skill validator and `lorebin doctor` passed.
