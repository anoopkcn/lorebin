# 0.13 - Define how to score agents that look for evidence on their own

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-16T21:47:38.423Z
- UPDATED: 2026-12-16T22:00:04.366Z
- SLUG: discovery-cases
- TAGS: roadmap, v0.13
- FILES: tests/agents/cases.tsv, tests/agents/README.md, tests/agents/check-output.sh
- DEPENDS-ON: chkhzgchasp9
- SOURCE: mknpat8q699z, nwz193t4g55g
- FILES: tests/agents/discovery/README.md
- FILES: tests/agents/discovery/cases.tsv
- FILES: tests/agents/discovery/records.tsv
- FILES: tests/agents/discovery/jobs.cjs
- FILES: tests/agents/discovery/check-patch.sh
- VERIFIED: 2026-12-16

## Objective

Build a repeatable test of whether an agent can discover and use evidence from a normal request. The earlier 112 trials supplied a relevant record for a known line. This comparison must also cover requests where no record should guide the answer.

## Acceptance criteria

- Choose both investigations and code changes. Include useful history, missing evidence, unrelated matches, stale findings and conflicting decisions. Reuse a negative example from `chkhzgchasp9` and include cases held out from ranking work.
- Freeze the starting code, record snapshots, versions and prompts. Keep expected IDs, lookup locations and answers out of the prompts. Keep the earlier benchmark reproducible.
- For each case, identify the supporting passages, misleading records, expected behavior, checks for correctness and mistakes to count. Give credit for rechecking stale evidence, reporting unresolved conflicts and ignoring irrelevant matches.
- Score finding evidence separately from using it and solving the task. Make each required behavior discoverable. For the closed-pipe case, state the expected exit status in the request or supply a decision that explains it. Keep the original ambiguous trial separate.

## Resolution

The [discovery comparison](/tests/agents/discovery/README.md) keeps the historical benchmark intact. Five fixed requests cover two code changes and three investigations. The program and six record excerpts are synthetic so that no later Lorebin fixes or project instructions can reveal an answer. One case has an empty project history. The tests distinguish missing evidence from irrelevant advice, outdated observations and competing replacements. The pipe request specifies exit 1.

The earlier local 112-trial study (`zs7s55b7xd4h`) supplied known evidence. This comparison scores what an agent finds, what it uses and whether its answer passes independently. The plan fixes two rounds in opposite order and one unscored pilot per setup.

## Verification

Both patch checks failed on the initial program and passed on temporary fixes. Closing stdout entirely caused Node to reopen it, so the unrelated-error check now connects stdout to a read-only file and verifies that the write fails with a diagnostic. In a temporary checkout with the current settings, 59, 60 and 61 seconds produced 0, 1 and 1. The retry and retention commands printed 4 and 14.

## Verification conditions (2026-12-16T22:00:04.365Z)

- Observed platform: aarch64-macos
- Observed commit: 1fc3573c1b500405f7393ca69f800ddda2e5cdd4
- Observed local edits: yes
- Supplied tool: node=26.13.1
