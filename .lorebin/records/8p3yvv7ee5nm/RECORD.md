# 0.10 - Detect which verification conditions changed

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-15T22:04:02.089Z
- UPDATED: 2026-12-16T01:43:18.588Z
- SLUG: evidence-drift
- TAGS: roadmap, v0.10
- FILES: src/verification.zig, src/Project.zig, tests/cli.sh
- REQUIRES: 5q9xdm994nrp
- SOURCE: s9mgd93vz9et, 941zdc1kdvaz
- FILES: src/evidence.zig
- FILES: src/main.zig
- VERIFIED: 2026-12-16
- ACTION: {"id":"8p3yvv7ee5nm","action":"create","statement":"4e7f10891253bfdd7251193c22f73f8f475607e6b0b2e5c540b6bfcae87f25e7","created":{"at":"2026-12-15T22:04:02.089Z"},"data":{}}
- ACTION: {"id":"import-8p3yvv7ee5nm","action":"close","statement":"4e7f10891253bfdd7251193c22f73f8f475607e6b0b2e5c540b6bfcae87f25e7","created":{"at":"2026-12-25T09:12:04.185Z","actor":"import"},"data":{"result":"unknown","reason":"The task was closed before import. The original closure time and outcome are unknown."}}

## Objective

Compare the recorded conditions with the current checkout and available version information. Tell the reader exactly what changed and which comparisons were impossible.

## Acceptance criteria

- Compare relevant files against the recorded revision, including same-day commits, staged changes and local edits. Distinguish an unrelated commit from a change to a recorded input.
- Report changed, unchanged and unknown conditions separately. Cover a missing revision, a removed file, a changed dependency, missing version information and a project without Git.
- Preserve the existing date-based check for older records and identify approximate results. Keep normal searches free of per-record Git calls. Rechecking must leave the verification date untouched.

## Resolution

Compare the last check on the verified day against the current platform, supplied versions and selected inputs. Explicit inputs take precedence over `FILES`. A clean Git commit lets Lorebin compare the index with the tested revision and detect unstaged edits independently. A missing revision, local edits at the time of the check or missing version information can leave a comparison unknown.

Date-only checks keep the existing UTC day cutoff. When a check has no Git revision, a later file modification time gives an approximate warning. The comparison never advances the verification date.

An early test flagged an unchanged file after moving it away and back. Git's fast diff reported a timestamp change with automatic index refresh disabled. Reading porcelain status with optional locks disabled checks the contents and leaves the index untouched.

## Verification

On arm64 macOS, Debug and ReleaseSafe passed all 42 unit tests and five shell suites. The CLI tests cover unrelated and relevant commits on the same day, staged changes, local edits, restored files, removals, dirty checks, unavailable revisions, date-only records, missing Git and version comparisons. They compare the Git index and original Markdown before and after the checks. The Windows x64 build cross-compiled. Windows and Linux execution remain untested.

## Verification conditions (2026-12-16T01:43:18.588Z)

- Observed platform: aarch64-macos
- Observed commit: ee152be2701f2e5b2b78e5e71dc77ecedb407b27
- Observed local edits: yes
- Supplied tool: zig=0.17.1
- Supplied tool: git=2.56.0
- Supplied input: src/evidence.zig
- Supplied input: src/verification.zig
- Supplied input: src/main.zig
- Supplied input: tests/cli.sh
