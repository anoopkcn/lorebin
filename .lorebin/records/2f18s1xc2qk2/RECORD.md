# Update the README for retrieval and coding agent setup

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-12T06:01:35.966Z
- FILES: README.md
- SOURCE: c52v4ctw6b79, tn8s7yza9avh
- VERIFIED: 2026-12-12
- ACTION: {"id":"2f18s1xc2qk2","action":"create","statement":"00f8e05db19343b595c8bd7d28a65557b03cf737e87aac02a193b0ee48240607","created":{"at":"2026-12-12T06:01:35.966Z"},"data":{}}
- ACTION: {"id":"import-2f18s1xc2qk2","action":"close","statement":"00f8e05db19343b595c8bd7d28a65557b03cf737e87aac02a193b0ee48240607","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Resolution

The README walks through a task from creation to handoff and retrieval. It introduces the skill for all five agents, explains shared project installs and identifies the features added in version `0.2.0`.

## Verification

In a temporary project, I saved the ID returned by `new`, copied the Markdown example into the record and checked the output of `resume`. After appending verification and closing the task, `context "broken link"` matched `links` in the title. I also checked file lookup, linked notes, skill setup, project status and the removal preview.

In `tests/zenv`, `search "reinstall"` returned no lines. With a 300-byte budget, `context "reinstall"` returned the failed attempt, findings and resolution. The summary from `resume r3nw` confirmed the workaround.
