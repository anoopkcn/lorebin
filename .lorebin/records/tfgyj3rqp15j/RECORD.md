# Link sentences pass the unit, shell, Node and TMP checks

- TYPE: note
- CREATED: 2026-12-26T10:29:03.958Z
- UPDATED: 2026-12-26T10:29:03.958Z
- FILES: src/interfaces/cli/records.zig, tests/relations.sh
- CLAIM: c-5988yhcrf1jj
- PRODUCER: akc
- RUN: c-5988yhcrf1jj
- EVENT: tfgyj3rqp15j
- CHECK: passed
- SOURCE: b12p99sj74sy@978f689c6dd30c613657e22c8ffeef27e4b6bc39f91089bd5ae1f760d47a4665
- ACTION: {"id":"tfgyj3rqp15j","action":"create","statement":"99bbb0fa0e7a9dcd88365ef905cade771bee594d6b46ec01f8fca3e2ebf4b110","created":{"at":"2026-12-26T10:29:03.958Z","actor":"akc"},"data":{"producer":"akc","run":"c-5988yhcrf1jj","event":"tfgyj3rqp15j"}}

On 2026-12-26 commit 0112b6f passed 125 unit tests, 42 offline Node tests and all 19 shell suites on macOS with Zig 0.17.1. The TMP check passed 10 of 10 with a patched copy that calls `edit --link`.

`tests/checks.sh` failed in the first full run because it expects no error output from valid commands. It now runs those commands with `--quiet`, which hides link sentences and keeps warnings. The suite was rerun alone and passed. A deliberately misspelled subject still made it fail.

The documented CSV walkthrough was run in a terminal and the page shows its output. Whether agents notice wrong links more often has not been measured.
