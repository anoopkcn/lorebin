# Measure engineering memory across five fresh agent sessions

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-17T03:07:41.027Z
- UPDATED: 2026-12-17T03:23:51.495Z
- FILES: tests/agents/lifecycle/run.cjs
- SOURCE: h241yyygkkmc
- FILES: tests/agents/lifecycle/case.cjs
- FILES: tests/agents/lifecycle/results.cjs
- FILES: tests/agents/lifecycle/replay.cjs
- FILES: tests/agents/lifecycle/README.md
- FILES: tests/agents/lifecycle/results.json
- FILES: tests/agents/handoff/client.cjs
- FILES: tests/agents/README.md
- VERIFIED: 2026-12-17

Compare Git, plain Markdown, main and new-design on the same investigation, optimization, dependency upgrade, policy change and follow-up. Run fresh sessions on a lower-cost model and report transfer, mistakes and maintenance costs.

## Resolution

The [multi-session benchmark](/tests/agents/lifecycle/README.md) runs five fresh sessions per setup. It changes a bundled transport driver and a policy while expiring the original traces. The [session results](/tests/agents/lifecycle/results.json) preserve the handoffs, measured replay lines, settings, token counts and answers. Run `node tests/agents/lifecycle/results.cjs` to rescore offline.

## Findings

In one comparison with gpt-6-luna, Git commit bodies and both Lorebin builds passed six transfer checks each. Markdown passed three. All four ended with the right policy. No setup repeated the initial failure or deployed obsolete guidance at the end of a session. The Git handoff recorded an intermediate result. The decision on main cited an older experiment. Finding k1jjcywjrhva describes a transcription error on new-design. The scores alone missed all three problems.

## Verification

The offline check exercised 20 checkouts and negative cases. All 20 comparison sessions used the shell. The earlier pilot had 12 sessions without shell calls and is reported separately. The Git reader wrote a draft after receiving conflicting instructions. Its answer and usage survived the runner assertion. The collector reads all four final answers directly. The corrected read-only prompt passed offline checks. The published scores, cost tables, build hashes and original protocol hash match the raw data. The existing handoff check validated 32 cases and `zig build test` passed all 13 steps.

## Verification conditions (2026-12-17T03:23:51.495Z)

- Observed platform: aarch64-macos
- Observed commit: 63e1489bc022c339a546b6c9fe6dfebaa6d421de
- Observed local edits: yes
- Supplied tool: node=26.13.1
- Supplied tool: zig=0.17.1
- Supplied input: tests/agents/lifecycle/run.cjs
- Supplied input: tests/agents/lifecycle/results.cjs
- Supplied input: tests/agents/lifecycle/results.json
