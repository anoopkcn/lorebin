# Connections move out of the registry without losing any

- TYPE: note
- CREATED: 2026-12-27T14:20:11.699Z
- UPDATED: 2026-12-27T14:20:11.699Z
- FILES: tests/suggestions.sh, tests/cli.sh
- CONTEXT: os=macos
- CLAIM: c-20mdsbpp13rq
- PRODUCER: akc
- RUN: c-20mdsbpp13rq
- EVENT: h78q059ffbj8
- CHECK: passed
- SOURCE: 8cb50j52gp9h@065da18e033075552ea05ca000cb900b17c98851532b28ad7ac450117b33173c
- ACTION: {"id":"h78q059ffbj8","action":"create","statement":"f67ebe56c307db9f308eaf81256fc1d89248ec86e140daa5feb7ac0cb91caa51","created":{"at":"2026-12-27T14:20:11.699Z","actor":"akc"},"data":{"producer":"akc","run":"c-20mdsbpp13rq","event":"h78q059ffbj8"}}

On 2026-12-27, the uncommitted change on top of 6137ee1 passed 129 unit tests, 20 shell scripts and 44 offline benchmark checks on macOS. The tests ran in parallel rather than through one 'zig build test'. The 10 TMP checks passed too.

In 25 rounds, two connect commands and six list commands ran at once in a project whose connections were still in the registry. No connection was lost and no command failed.

Until a normal command has moved a checkout's connections, read-only commands there do not see them. After the move, version 0.22.1 cannot connect projects through that registry.
