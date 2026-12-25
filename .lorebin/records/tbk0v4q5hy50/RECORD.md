# Put setup and help first in the CLI and after global options on the website

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T18:42:54.878Z
- VERIFIED: 2026-12-14
- FILES: website/docs/index.html
- FILES: README.md
- SOURCE: k6xk2cqqz6bz
- FILES: src/help.zig
- FILES: src/main.zig
- FILES: skills/lorebin/SKILL.md
- FILES: website/index.html
- ACTION: {"id":"tbk0v4q5hy50","action":"create","statement":"a0c5d840a5171eba59c3ad2eb6301abb402e6e51874851081c4c42cd4f006e6c","created":{"at":"2026-12-14T18:42:54.878Z"},"data":{}}
- ACTION: {"id":"import-tbk0v4q5hy50","action":"close","statement":"a0c5d840a5171eba59c3ad2eb6301abb402e6e51874851081c4c42cd4f006e6c","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

Setup and help is the first command group in `lorebin help`. The website reference explains Global options first, then Setup and help. The CLI, README, agent guide and website use `list --inbox` and `list --outbox`. Both flags select a suggestion list and share the filters documented in `lorebin help list`.

## Verification

All 18 unit tests, both shell suites and the smoke test passed. The CLI rejects the old positional forms and the two flags together. Two temporary checkouts shared a suggestion and only the accepting checkout gained a record.

I ran the README walkthrough, all 11 website examples and all nine examples in the bundled agent guide against the local build. The menu in the tagged v0.4.5 source predates the new commands. Both builds report the same version, so the installation instructions use `lorebin help` to check which commands are available.

In headless Chrome I checked the order of the command groups, navigation links and expand and collapse controls at widths of 360, 390, 768 and 1440 pixels. The three-column table of skill paths made the page wider than a phone screen. The replacement list fit at all four widths. All 140 links checked against documentation anchors resolved.
