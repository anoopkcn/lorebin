# JSON output and the shared API move to version 4

- TYPE: note
- CREATED: 2026-12-26T10:48:29.743Z
- UPDATED: 2026-12-26T10:48:29.743Z
- FILES: src/interfaces/cli/Output.zig, src/protocol.zig
- CLAIM: c-waam82yt9ff0
- PRODUCER: akc
- RUN: c-waam82yt9ff0
- EVENT: p980fsbwyvsg
- CHECK: passed
- SOURCE: 7wjhjcdk8hgq@68a7000b7443540940e0050ea6a0e3199be5b1c11d663b8c036da079462121cf
- ACTION: {"id":"p980fsbwyvsg","action":"create","statement":"7dded7cef0cfb2bb977ca262615517b41c71da49a8d2ddb684c0a2d71c16bb3e","created":{"at":"2026-12-26T10:48:29.743Z","actor":"akc"},"data":{"producer":"akc","run":"c-waam82yt9ff0","event":"p980fsbwyvsg"}}

Version 3 already means 0.20.2 and 0.21.0, and the fields changed after 0.21.0. Compared with 0.21.0, task_at_report became task_at_save, commands.report became commands.add, and link changes moved to a top-level links list in edit --json.

The shared API changed too. A 0.21.0 client that joined a host running the current build could not claim a task and only saw 'Invalid arguments'. A new client could claim from a 0.21.0 host and then failed to save its result. Both versions are now 4, and the endpoint is /v4/project. A new client on a 0.21.0 host now stops at the join and says to install the same version. A 0.21.0 client on a new host stops there with 'The service returned an invalid response'.

The changes are described in releases/v0.22.0.md. Checked on branch release-0.22-prep before committing: 125 of 125 unit tests, 19 of 19 shell suites, 43 of 43 Node tests and 10 of 10 checks against TMP commit f620776 passed. Linux and Windows were not tested.
