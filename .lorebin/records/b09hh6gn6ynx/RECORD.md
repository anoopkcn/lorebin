# Cite records from other projects in local inbox suggestions

- TYPE: task
- STATUS: CLOSED
- CREATED: 2026-12-14T21:34:15.963Z
- FILES: src/main.zig, src/Suggestion.zig, tests/cli.sh
- SOURCE: kk9y57qvwrsb
- FILES: src/help.zig
- FILES: README.md
- FILES: skills/lorebin/SKILL.md
- FILES: website/docs/index.html
- VERIFIED: 2026-12-14

## Objective

Let a local inbox suggestion cite one record from another registered project. Preserve the full `SOURCE` link on acceptance and keep the suggestion private to the current project. Outbox submissions still require a local source.

## Resolution

Use `new TITLE --inbox --source PROJECT/ID` or `--source PROJECT/SLUG`. Lorebin checks the selected checkout at submission and uses the full project and record IDs for duplicate detection. Citing a record requires no connection and sends nothing to the other project.

Acceptance preserves the external `SOURCE` even if that checkout is unavailable. Sources in the current project still have to exist in the accepting checkout, including when the reference includes the project ID. The existing registry column holds both forms, so the schema stays unchanged.

## Verification

On macOS with Zig 0.17.1, the Debug and ReleaseSafe suites each passed all 18 unit tests and both shell suites. The smoke test, Zig formatting and Git whitespace checks passed.

In two temporary projects, the original CLI rejected the qualified source with exit code 2. The rebuilt CLI accepted it with local search scope and no connection. The accepted record had the full `SOURCE` and `SUGGESTION` IDs. Resubmitting by slug returned the original outcome. The CLI suite covers offline acceptance, missing and ambiguous sources, private suggestions, forks with identical record IDs, duplicate submissions and outbox restrictions.
