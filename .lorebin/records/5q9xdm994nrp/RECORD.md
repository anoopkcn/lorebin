# 0.10 - Record the revision and conditions of a verification

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:03:54.942Z
- UPDATED: 2026-12-16T01:02:48.045Z
- SLUG: evidence-capture
- TAGS: roadmap, v0.10
- FILES: src/Record.zig, src/verification.zig, src/index.zig, tests/cli.sh
- SOURCE: s9mgd93vz9et, w0tp5m2hnc4a
- FILES: src/main.zig
- FILES: src/help.zig
- FILES: skills/lorebin/references/records.md
- FILES: skills/lorebin/references/handoff.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-16
- ACTION: {"id":"5q9xdm994nrp","action":"create","statement":"ad7447219effdefda3733e7d504dd0d7753f0c19fe63d126d4c7444f632dc5af","created":{"at":"2026-12-15T22:03:54.942Z"},"data":{}}
- ACTION: {"id":"import-5q9xdm994nrp","action":"close","statement":"ad7447219effdefda3733e7d504dd0d7753f0c19fe63d126d4c7444f632dc5af","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Let a maintainer record exactly what they tested. Keep a plain `VERIFIED` date sufficient for older records and simple checks.

## Acceptance criteria

- Define optional Markdown fields for the tested revision, local edits, selected dependency or tool versions, platform and relevant inputs. Make clear which values the user supplied and which the tool observed.
- Keep the command usable without Git. Do not copy the full environment or run commands from records. Show that an unrelated secret in the environment stays out of Markdown, the index and output.
- Round-trip a date-only record and a record with two checks under different conditions through creation, editing, synchronization and a fresh index. Preserve free-form text and earlier observations.

## Resolution

Use `new` or `edit` with `--verified YYYY-MM-DD` for a date alone. Use `--verified now` after a check to append the UTC time, platform, Git commit and local edit status. Without Git, the commit is unavailable and the edit status is unknown. The status covers staged, unstaged and untracked project files outside `.lorebin`. It cannot tell which inputs changed. A check records only the versions and project-relative input paths the user selects with `--tool`, `--dependency` and `--input`.

Each check has its own Markdown section so even identical timestamps keep distinct observations. The existing index stores the sections and the full Markdown. `show ID --full --json` reads the sections on demand and separates observed fields from supplied values in `.result.checks`. Date-only records keep their previous JSON format. Search requires no additional Git calls.

## Verification

Debug and ReleaseSafe passed 40 unit tests and five shell suites on arm64 macOS. The smoke test, formatting, diff checks and Windows x64 cross-build passed. Windows and Linux execution remain untested.

The CLI tests preserved the original text, date-only records and two distinct checks across edits, sync and an index rebuild. They verified that a command-like version stayed literal and an unrelated environment value was absent from the Markdown, both indexes and JSON output. A separate nested checkout test covered unstaged and untracked changes, ignored files and edits outside the project. The Git index stayed unchanged during capture. The index test also recovered two checks with the same timestamp and kept a later example out of the observed fields.

A note with a timestamped heading and an ordinary bullet list originally lost its summary and produced an empty check in JSON. The regression test now verifies that both views require a recognized field. Creating a check after an unclosed code fence also reports the problem in the new record without naming a file that does not exist.

## Verification conditions (2026-12-16T00:57:41.361Z)

- Observed platform: aarch64-macos
- Observed commit: 799373668c4e5c77bad4378384ab9579ed102130
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied input: build.zig.zon
- Supplied input: src/verification.zig
- Supplied input: src/Record.zig
- Supplied input: src/main.zig
- Supplied input: tests/cli.sh
