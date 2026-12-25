# Remove obsolete command routing and consolidate the CLI reference

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-18T19:36:24.843Z
- UPDATED: 2026-12-18T19:50:48.986Z
- CHECK: required
- FILES: src/main.zig, src/help.zig, website/docs/index.html
- ACTION: {"id":"bgrmk89z0egk","action":"create","statement":"d7702194732dc805d2e5db0a6011d0bc371a5ed28831c69b5fd1bcd7574c4de3","created":{"at":"2026-12-18T19:36:24.843Z"},"data":{}}
- ACTION: {"id":"import-bgrmk89z0egk","action":"close","statement":"d7702194732dc805d2e5db0a6011d0bc371a5ed28831c69b5fd1bcd7574c4de3","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Use work list --ready for available tasks. Keep work reopen limited to status changes. The parser, help and completion share command definitions. Standalone and hosted acceptance now read project state. Updated the guide, site and benchmark runner.
