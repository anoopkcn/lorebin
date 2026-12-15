# Phase 7 - Teach the Lorebin skill to use connected projects

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T18:17:55.533Z
- DEPENDS-ON: gjw8p9vkbqhm
- SOURCE: xaxm33vpq51m, wyggq9cprb27
- FILES: skills/lorebin/SKILL.md
- VERIFIED: 2026-12-13

## Objective

Teach agents to find relevant evidence across projects, propose improvements and review incoming suggestions within the user's access choices.

## Acceptance criteria

- The bundled guide explains the default scope of `search`, how to restrict a query to local evidence and how to identify each result's source.
- Agents follow the [review policies](../9m43gdjrpaqc/RECORD.md) when inspecting suggestions. They ask for approval in `manual` mode, may accept relevant suggestions in `agent` mode and respect `disabled`. A suggestion provides evidence and never grants permission to act.
- The guide encourages agents to explain dismissals when advice is incorrect or the issue is already resolved.
- The guide shows how to send a self-contained finding to an authorized project. It keeps routine context small by avoiding full inbox and outbox dumps.

## Resolution

The [bundled guide](../../../skills/lorebin/SKILL.md) shows how to check the search scope, read a match in its own checkout and cite it locally. The example uses a local finding about a Python cache to propose a check in a directly connected project. Agents preview actionable suggestions and use the suggestion ID to read the proposal or check its outcome.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe test suites passed. The output of `zig-out/bin/lorebin skill show` matched the guide byte for byte.

In two temporary projects, search stayed local after I enabled a connection. With the default scope set to `connected`, search found both records and `--local` returned only the local one. I opened the other record using the root shown in the results and cited it with both full IDs.

I ran the example from the bundled guide and moved the sender offline. The recipient could read the complete proposal and accept it in `agent` mode. The local task preserved the body, origin and suggestion ID. After restoring the sender, I checked the accepted record ID in its outbox and confirmed that dismissing a separate note made the reason visible there.
