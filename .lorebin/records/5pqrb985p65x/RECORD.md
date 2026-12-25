# let agents retrieve detailed instructions on demand

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T02:03:46.100Z
- TAGS: agents
- FILES: skills/lorebin/SKILL.md
- FILES: skills/lorebin/references/records.md
- FILES: skills/lorebin/references/handoff.md
- FILES: skills/lorebin/references/suggestions.md
- FILES: skills/lorebin/references/connections.md
- FILES: skills/lorebin/references/query.md
- FILES: build.zig
- FILES: src/skill.zig
- FILES: src/main.zig
- FILES: src/help.zig
- FILES: tests/skill.sh
- FILES: tests/release.sh
- FILES: README.md
- FILES: website/docs/index.html
- FILES: .gitattributes
- VERIFIED: 2026-12-15
- ACTION: {"id":"5pqrb985p65x","action":"create","statement":"d5be4f3e50db588fae98105f62a6013b6092eac3861b1a3a238a67de392c2cd4","created":{"at":"2026-12-15T02:03:46.100Z"},"data":{}}
- ACTION: {"id":"import-5pqrb985p65x","action":"close","statement":"d5be4f3e50db588fae98105f62a6013b6092eac3861b1a3a238a67de392c2cd4","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}


The current lorebin skill show produces 2,734 words (17 KB). I'd make the initial guide much shorter and let agents retrieve detailed instructions on demand. That would reduce the context cost of using Lorebin today.

## Resolution

`lorebin skill show` now prints 379 words, down from 2,806 in the checkout before the change. The short guide covers routine lookups, appending findings, read-only work, approvals and sharing. Agents can load one workflow with `lorebin skill show TOPIC`. The available topics are `records`, `handoff`, `suggestions`, `connections` and `query`.

The binary embeds all five topics. The installed skill still loads the guide from the executable. CLI tests limit the default guide to 400 words and check a separate word limit for each topic.

## Verification

Debug and ReleaseSafe tests, the smoke test and skill validation passed on macOS with Zig 0.17.1. The CLI tests checked the default guide and each topic against the Markdown source in text and JSON. All five release archives passed the packaging checks. The installer test compared the packaged macOS executable's output with the source files. I did not run the Linux or Windows executables.

In a temporary project with manual acceptance, an independent agent loaded the short guide and the suggestions topic, reproduced a CSV bug, recorded its own findings and left the submitted report pending for approval. Separate temporary projects exercised the examples for recording findings, handing off and closing a task, querying the index and citing another project.
