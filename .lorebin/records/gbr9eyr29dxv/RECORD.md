# 0.13 - Run the same agent tasks with four ways to access project history

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-16T21:47:49.042Z
- UPDATED: 2026-12-16T22:05:00.306Z
- SLUG: discovery-runner
- TAGS: roadmap, v0.13
- FILES: tests/agents/prepare.sh, tests/agents/prompt.sh, tests/agents/lookup.sh, tests/agents/check.sh, tests/agents/series.sh, tests/agents/evidence.sh, tests/agents/measure.sh
- DEPENDS-ON: thqmw4erab8f, dqwx0tg46bmn
- SOURCE: nwz193t4g55g
- FILES: tests/agents/discovery/run.cjs
- FILES: tests/agents/discovery/lookup.cjs
- FILES: tests/agents/discovery/README.md
- VERIFIED: 2026-12-16

## Objective

Extend the [agent benchmark](/tests/agents/README.md) so each case can run in four isolated setups. Hold the task, starting code, Git history, model settings and time limits constant.

## Acceptance criteria

- Give the Git-only setup no access to Lorebin records, tools or skills. In the manual setup, make the CLI available and let the agent choose when to search. In the guided setup, add the project skill. In the automatic setup, also supply results from a repeatable lookup based on the request or checkout.
- Use the same binary and record snapshot in the three Lorebin setups. The automatic lookup must work without the answer key, a handpicked record or a hidden source location. Preserve empty results.
- Log the lookup source, query, returned IDs, records opened, warnings and elapsed time. Distinguish evidence supplied to the agent from evidence it requested. Check that any final diff review covers the patch being scored.
- Run a local check for each setup with a positive and an empty case. Verify isolation, correct skill loading, accurate logs and repeatable preparation. Document the commands, retain the earlier trial procedure and run `zig build test`.

## Resolution

The [runner](/tests/agents/discovery/run.cjs) creates fresh synthetic projects for Git alone, manual lookup, skill guidance and automatic search. All use the same starting commits. The three Lorebin setups use one binary. Automatic search takes the request verbatim and has no access to the answer key. The checkout contains the fixture, local Git history and, where applicable, the read-only CLI wrapper and project history. The historical benchmark stays separate.

An early check counted IDs from links inside search results. The [lookup log](/tests/agents/discovery/lookup.cjs) now counts returned record headings and records opened by the agent separately. It also checks the final staged and unstaged patch hashes against any reviews.

## Verification

I ran `node tests/agents/discovery/run.cjs check` with the binary built from `1fc3573`. All 20 combinations started at `889631c3ff8363ae50fee46a2b0e98ba92ba315b`. The checks covered the supplied skill, empty results, hit IDs, changed settings, competing decisions and a stale diff review. The suite passed `zig build test --summary all` on macOS. The first sandboxed launch failed before a session started. All four live pilot sessions completed when the parent could initialize the CLI and the individual sessions used workspace sandboxes.

## Verification conditions (2026-12-16T22:05:00.305Z)

- Observed platform: aarch64-macos
- Observed commit: 9dceca1c0cd098aeb2f906a492a96244626efce1
- Observed local edits: yes
- Supplied input: tests/agents/discovery/run.cjs
- Supplied input: tests/agents/discovery/lookup.cjs
