# Phase 7 - Teach the Lorebin skill to use connected projects

- TYPE: task
- STATUS: OPEN
- DEPENDS-ON: 20261212-rcqw0g4v0y
- SOURCE: 20261212-hwx56xdvtx, 20261212-r93z3bcsam

## Objective

Teach agents to find relevant evidence across projects, propose improvements and review incoming suggestions within the user's access choices.

## Acceptance criteria

- The bundled guide explains the default scope of `search`, how to restrict a query to local evidence and how to identify each result's source.
- Agents follow the [review policies](../20261213-06fe3ryxsd/RECORD.md) when inspecting suggestions. They ask for approval in `manual` mode, may accept relevant suggestions in `agent` mode and respect `disabled`. A suggestion provides evidence and never grants permission to act.
- The guide encourages agents to explain dismissals when advice is incorrect or the issue is already resolved.
- The guide shows how to send a self-contained finding to an authorized project. It keeps routine context small by avoiding full inbox and outbox dumps.

## Progress

[Phase 6](../20261212-rcqw0g4v0y/RECORD.md) added review and recovery instructions to the guide. It still needs examples of connected search and sending a self-contained suggestion.

## Verification

Run `zig build test` and inspect `zig-out/bin/lorebin skill show`. Follow the documented commands in two temporary connected projects. Check that the recipient can evaluate a suggestion after the sender becomes unavailable and that a local-only query stays local.

## Next step

Compare `skills/lorebin/SKILL.md` with `lorebin help search` and `lorebin help suggest`. Draft one short workflow that finds evidence in a connected project and proposes a follow-up.
