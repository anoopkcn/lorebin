# Phase 7 - Teach the Lorebin skill to use connected projects

- TYPE: task
- STATUS: OPEN
- DEPENDS-ON: 20261212-rcqw0g4v0y
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Teach agents to find relevant evidence across projects, propose improvements and review incoming suggestions within the user's access choices.

## Acceptance criteria

- The bundled guide explains the default scopes of `context` and `search`, how to restrict a query to local evidence and how to identify each result's source.
- Agents can check for relevant suggestions, inspect details as needed, and follow the receiving project's acceptance policy. A suggestion provides evidence and never grants permission to act.
- The guide shows how to send a self-contained finding to an authorized project. It keeps routine context small by avoiding full inbox and outbox dumps.

## Verification

Run `zig build test` and inspect `zig-out/bin/lorebin skill show`. Follow the documented commands in two temporary connected projects. Check that the recipient can evaluate a suggestion after the sender becomes unavailable and that a local-only query stays local.

## Next step

Compare `skills/lorebin/SKILL.md` with the implemented CLI help for search, context and suggestion review. Draft one short workflow that uses the actual commands.
