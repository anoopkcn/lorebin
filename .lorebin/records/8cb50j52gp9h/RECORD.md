# Keep connections in the project and describe what each one uses

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-27T14:20:11.648Z
- UPDATED: 2026-12-27T15:00:56.382Z
- TAGS: connections
- FILES: src/storage/Connections.zig, src/storage/Registry.zig
- SOURCE: teryt9f06jw6
- ACTION: {"id":"8cb50j52gp9h","action":"create","statement":"e6b2b1b16ac11ee24b16b0ae119bf4074995189d36b079e0d5bedabf070af351","created":{"at":"2026-12-27T14:20:11.648Z","actor":"akc"},"data":{}}
- ACTION: {"id":"dzn71c7wce3d","action":"edit","statement":"5b69825dbb5f1d05db05eaddee62a4f0158b3a6a043cca415d8cf47763a3d997","created":{"at":"2026-12-27T14:20:32.009Z","actor":"akc"},"data":{}}
- ACTION: {"id":"a0mc7zqqqnke","action":"close","statement":"5b69825dbb5f1d05db05eaddee62a4f0158b3a6a043cca415d8cf47763a3d997","created":{"at":"2026-12-27T14:20:32.009Z","actor":"akc"},"data":{"claim":"c-20mdsbpp13rq","result":"completed"}}
- ACTION: {"id":"mkmkxynss93c","action":"edit","statement":"709a56a315441ceb69eceb72a24dca9fd18303c09eff978647b7ed4c0587c7c6","created":{"at":"2026-12-27T15:00:56.382Z","actor":"akc"},"data":{}}

Connections lived in the machine registry and said nothing about why two projects are connected, so an agent finishing a change could not tell whom it affects.

Move connections to .lorebin/connections, ignored by Git, and drop them from the registry. Let a project describe what it uses from another, and show that to the other project in 'finish' and 'project --connections'.

## Resolution

Connections and their descriptions are in .lorebin/connections, which Git ignores. The registry no longer has a connections table. The first normal command in a checkout moves its existing connections and removes them from the registry.

'project --connect PROJECT --message TEXT' writes a description. It uses the same option as other commands, as the user asked. 'project --connections' shows it on both sides, and 'finish' lists what connected projects use from this one. With --json, 'finish' returns the list in .dependents.

An entry is enabled only under a header with this checkout's identity, so copies, clones and forks grant nothing.

## Findings

Until a project's connections have moved out of the registry, 'project --connections --read-only' prints nothing there, because a read-only command cannot move them. Any normal command in that project fixes it. On 2026-12-27 hay and zenv had not moved yet.
