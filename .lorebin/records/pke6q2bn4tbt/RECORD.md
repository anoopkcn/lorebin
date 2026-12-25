# Lorebin matched the TMP histories and all 729 assessment scopes

- TYPE: note
- CREATED: 2026-12-25T08:51:02.248Z
- UPDATED: 2026-12-25T08:51:02.248Z
- FILES: spec/check-lorebin.cjs, tests/temporal.sh, tests/lifecycle.sh
- SOURCE: apzr7dwghhm3
- COMMAND: zig build && node --test spec/check-lorebin.cjs
- ACTION: {"id":"create","action":"create","revision":"41df9022d993decd756837bfdc3d500dbc40f0f80849279d0a0711f5b5d88c28","created":{"at":"2026-12-25T08:51:02.248Z","actor":"akc"},"data":{"command":"zig build && node --test spec/check-lorebin.cjs"}}

All 18 checks passed with Zig 0.17.1. The CLI matched the four draft histories, three rule scenarios and five task cases. It agreed with the draft reader on all 729 combinations of site and OS for the claim, observation and question. A shared host rejected a worker attempting to pause a rule. These checks cover current decisions after each operation. Reading one historical record cannot reconstruct the whole project at that time.
