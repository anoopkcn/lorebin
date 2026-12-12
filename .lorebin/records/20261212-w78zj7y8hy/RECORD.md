# Unify ranked search on one SQLite full-text index

- TYPE: task
- STATUS: OPEN
- FILES: src/index.zig, src/metadata.zig, src/ContextQuery.zig, src/retrieval.zig, src/main.zig, src/help.zig, tests/cli.sh, tests/smoke.sh, README.md, skills/lorebin/SKILL.md
- SOURCE: 20261212-vt9yhmp8yn

## Objective

Replace the separate line-based and ranked commands with one ranked `search` command. Compare it with the previous `context` command before deciding whether to commit.
