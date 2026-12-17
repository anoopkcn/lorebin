# give variables a different color in website docs

- TYPE: work
- STATUS: CLOSED
- CREATED: 2026-12-15T03:20:32.856Z
- FILES: website/docs/index.html
- FILES: website/style.css
- VERIFIED: 2026-12-15

varibles like IDs and slugs are variables do in examples they should have a different color, right now everything is blue

## Resolution

The documentation highlights placeholders, sample IDs, slugs and shell variables in plum on light backgrounds and pink in dark code blocks. The HTML uses `<var>` so the highlighting works without JavaScript. Short IDs stay together across line breaks.

## Verification

In Chrome, the documentation fit without horizontal scrolling at widths of 320, 390, 411, 768 and 1280 pixels. All 34 code blocks kept their original text. The local links resolved, and the command reference expanded correctly. The first task example produced the documented Markdown structure. `zig build test` passed.
