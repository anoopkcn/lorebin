# in the agent section of the website doc, explain when agent decides add/modify record

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-13T16:15:44.759Z
- FILES: website/docs/index.html
- VERIFIED: 2026-12-13

## Resolution

The agent guide explains when the Lorebin skill tells an agent to leave records alone, update an existing record or create a task, note or decision. The date test example shows how new evidence fits into the original task.

## Verification

The guidance matches `zig-out/bin/lorebin skill show`. All 80 internal links resolved, and the 39 navigation entries matched the headings in order. The first `zig build test` run failed in `tests/cli.sh` during concurrent CLI edits. Both reruns passed.
