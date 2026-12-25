# give variables a different color in website docs

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T03:20:32.856Z
- FILES: website/docs/index.html
- FILES: website/style.css
- VERIFIED: 2026-12-15
- ACTION: {"id":"pn3z8n4htazn","action":"create","statement":"20f8e7a20bb6d16210ed38d3bf2081929522468fde4eca22bdfa0bf09332ae50","created":{"at":"2026-12-15T03:20:32.856Z"},"data":{}}
- ACTION: {"id":"import-pn3z8n4htazn","action":"close","statement":"20f8e7a20bb6d16210ed38d3bf2081929522468fde4eca22bdfa0bf09332ae50","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

varibles like IDs and slugs are variables do in examples they should have a different color, right now everything is blue

## Resolution

The documentation highlights placeholders, sample IDs, slugs and shell variables in plum on light backgrounds and pink in dark code blocks. The HTML uses `<var>` so the highlighting works without JavaScript. Short IDs stay together across line breaks.

## Verification

In Chrome, the documentation fit without horizontal scrolling at widths of 320, 390, 411, 768 and 1280 pixels. All 34 code blocks kept their original text. The local links resolved, and the command reference expanded correctly. The first task example produced the documented Markdown structure. `zig build test` passed.
